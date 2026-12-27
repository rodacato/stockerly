class Portfolio < ApplicationRecord
  belongs_to :user
  has_one    :plan,               dependent: :destroy
  has_many   :positions,          dependent: :destroy
  has_many   :trades,             dependent: :destroy
  has_many   :assets,             through: :positions
  has_many   :snapshots,          class_name: "PortfolioSnapshot", dependent: :destroy
  has_many   :dividend_payments,  dependent: :destroy
  has_many   :exit_prices,        dependent: :destroy
  has_many   :decisions,          dependent: :destroy
  has_many   :saved_links,        dependent: :destroy
  has_many   :savings_statements, dependent: :destroy
  has_many   :scheduled_purchases, dependent: :destroy

  # How far back a historical figure may reach for the rate that settles it.
  # The longest legitimate hole in Banxico's FIX is Jueves and Viernes Santo
  # plus the weekend behind them — four days without a publication — and one
  # week leaves room for a missed publication on either side of it.
  MAX_RATE_STALENESS_DAYS = 7

  # Nothing before the inception is valued, so a trade recorded late moves it back.
  def started_by(date)
    update!(inception_date: date) if inception_date.nil? || date < inception_date
  end

  def open_positions
    positions.where(status: :open)
  end

  def closed_positions
    positions.where(status: :closed)
  end

  # Market value, not cost: the old invested_value was this same sum under a
  # name that promised the opposite. Cost basis is Position#cost_basis_in.
  def total_value(currency: user.preferred_currency)
    open_positions_with_assets.sum do |p|
      position_market_value_in(p, currency)
    end
  end

  # Honest gain/loss in the target currency: market value (today's FX) minus
  # cost basis (each trade's historical FX). The previous implementation
  # computed the gain in asset currency and converted that delta — which
  # ignored the FX gain/loss on the principal itself (Gemini #57). Example:
  # bought $100 of AAPL when FX was 20 MXN/USD (cost 2000 MXN); today
  # AAPL is still $100 but FX is 17 MXN/USD (value 1700 MXN). The user
  # actually lost 300 MXN; the old formula reported 0.
  def total_unrealized_gain(currency: user.preferred_currency)
    open_positions_with_trades.sum do |p|
      market = position_market_value_in(p, currency)
      cost   = p.cost_basis_in(currency)
      market - cost
    end
  end

  # `sector_of` lets a caller name the sector of an asset by something better
  # than the column (the provider overview), and an asset type where it has none.
  def allocation_by_sector(currency: user.preferred_currency, sector_of: ->(asset) { asset.sector })
    open_positions_with_assets.group_by { |p| sector_of.call(p.asset) }.transform_values do |group|
      group.sum { |p| position_market_value_in(p, currency) }
    end
  end

  def allocation_by_asset_type(currency: user.preferred_currency)
    open_positions_with_assets.group_by { |p| p.asset.asset_type }.transform_values do |group|
      group.sum { |p| position_market_value_in(p, currency) }
    end
  end

  def allocation_by_currency(currency: user.preferred_currency)
    open_positions_with_assets.group_by { |p| p.asset.currency }.transform_values do |group|
      group.sum { |p| position_market_value_in(p, currency) }
    end
  end

  def yesterday_snapshot
    snapshots.current.where(date: Date.yesterday).first
  end

  # Waits for a rebuild that read the trades before this change, or it would clear the mark.
  def outdate_snapshots(from:)
    with_lock { snapshots.where(date: from..).update_all(outdated: true) } # rubocop:disable Rails/SkipsModelValidations -- one flag, no rule to check
  end

  # Public so PortfolioSummary and PeriodReturnsCalculator can route through
  # the per-instance FX cache below — collapses what would otherwise be one
  # FxRate.find_by per position/snapshot into a single query per pair.
  # `at_date` makes a historical figure honest (ADR-009): revaluing an old
  # snapshot at today's rate reports FX movement on the principal as "no
  # change". Without it the behaviour is unchanged — today's rate, from the
  # single-row-per-pair `fx_rates`.
  # Shares of one asset held at the end of `date`, derived from the trades
  # rather than read off the position — which only ever knows today. Trades are
  # already rewritten into post-split terms by SplitAdjuster, so this is
  # directly comparable to Position#shares.
  def shares_held_on(asset, date)
    held = trades.kept.where(asset: asset).where(executed_at: ..date.end_of_day)

    held.buys.sum(:shares) - held.sells.sum(:shares)
  end

  def convert(amount, from:, to:, at_date: nil)
    return amount.to_d if from == to

    rate = at_date ? historical_rate(from, to, at_date) : current_rate(from, to)
    raise Trading::Domain::MissingFxRate, "Missing FX rate #{from}->#{to} (Portfolio##{id})" if rate.nil?

    amount.to_d * rate
  end

  private

  def current_rate(from, to)
    fx_rate_cache[[ from, to ]] ||= FxRate.find_by(base_currency: from, quote_currency: to)&.rate
  end

  # Banxico's FIX has no row for a weekend, a bank holiday or a publication it
  # missed, so a figure dated inside one of those holes settles against the
  # nearest prior rate — which is what a Mexican broker does. Past the window
  # the nearest prior rate answers a different question, so the figure absents
  # itself under ADR-0023 instead of being valued at a rate from another month.
  def historical_rate(from, to, date)
    key = [ from, to, date ]
    return fx_rate_cache[key] if fx_rate_cache.key?(key)

    fx_rate_cache[key] = settling_rate(from, to, date)
  end

  def settling_rate(from, to, date)
    quote = FxRateHistory.quote_on(base: from, quote: to, date: date)
    return nil if quote.nil?

    quote.rate if (date.to_date - quote.rate_date).to_i <= MAX_RATE_STALENESS_DAYS
  end

  def open_positions_with_assets
    open_positions.includes(:asset)
  end

  def open_positions_with_trades
    open_positions.includes(:asset, :trades)
  end

  def position_market_value_in(position, target_currency)
    raw = position.market_value
    raise Trading::Domain::MissingPrice, position.asset.symbol if raw.nil?

    convert(raw, from: position.asset.currency, to: target_currency)
  end

  def fx_rate_cache
    @fx_rate_cache ||= {}
  end
end
