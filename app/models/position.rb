class Position < ApplicationRecord
  # A split rewrites each leg at the column's scale, so a sold-out position can
  # sum to a few units of the last digit; that is zero, not an oversell.
  SHARE_RESIDUE = BigDecimal("1e-9")

  belongs_to :portfolio
  belongs_to :asset
  has_many   :trades, dependent: :destroy

  delegate :currency, to: :asset, allow_nil: true

  enum :status, { open: 0, closed: 1 }

  # Open, plus closed recently: a dividend is declared and paid weeks after its ex-date, and
  # selling does not undo one already earned. The window keeps the list from growing forever.
  RECENTLY_CLOSED = 90.days
  scope :held_lately, -> { open.or(closed.where(closed_at: RECENTLY_CLOSED.ago..)) }

  validates :shares,   presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :avg_cost, presence: true, numericality: { greater_than: 0 }

  before_update -> { closed? ? holding_exits.end! : holding_exits.give_back! }, if: :will_save_change_to_status?

  def market_value
    shares * asset.current_price if asset.current_price
  end

  def total_gain
    shares * (asset.current_price - avg_cost) if asset.current_price
  end

  def total_gain_percent
    return nil unless asset.current_price
    return 0 if avg_cost.zero?
    (asset.current_price - avg_cost) / avg_cost * 100
  end

  # Weighted-average cost-per-share in the target currency, derived from
  # each buy trade's historical fx_rate_at_execution. Falls back to the
  # native asset-currency avg_cost when the target matches asset.currency.
  #
  # Operates on the in-memory `trades` collection so a caller can preload
  # via `includes(:trades)` and avoid a per-position query (the call site
  # in PortfolioSummary#total_invested does this).
  def avg_cost_in(target_currency)
    return avg_cost.to_d if target_currency == asset&.currency

    running_avg_cost(trades.select { |t| t.discarded_at.nil? }, target_currency)
  end

  def cost_basis_in(target_currency)
    shares * avg_cost_in(target_currency)
  end

  # A trade may be paid in a currency other than its asset's (the SIC settles
  # a US-listed asset in pesos), so buys are stated in the asset's unit first.
  def recalculate_avg_cost!
    cost = running_avg_cost(trades.kept.to_a, asset.currency)
    return if cost.zero?

    update!(avg_cost: cost)
  end

  def shares_from_trades
    remaining = trades.kept.buys.sum(:shares) - trades.kept.sells.sum(:shares)
    remaining.abs < SHARE_RESIDUE ? 0.to_d : remaining
  end

  # Walked in trade order: a positive net total can still hide a sale nothing
  # covered. Pending [executed_at, side, shares] legs go after saved ones.
  # `corrected` are the shares a saved trade is about to have, by its id.
  def oversold?(pending = [], corrected: {})
    saved = trades.kept.map { |t| [ t.executed_at, t.id.to_i, t.side.to_s, corrected.fetch(t.id, t.shares).to_d ] }
    self.class.oversold?(saved + pending.map { |at, side, shares| [ at, Float::INFINITY, side, shares ] },
                         opening: saved.empty? ? shares.to_d : 0.to_d)
  end

  def self.oversold?(legs, opening: 0.to_d)
    held = opening
    in_order(legs, opening: opening).any? { |leg| (held += change(leg)) < -SHARE_RESIDUE }
  end

  # As recorded, except that a sale with no hour is some time of that day in Mexico: when nothing
  # before covers it, what was bought that same day comes first.
  def self.in_order(legs, opening: 0.to_d)
    waiting = legs.each_with_index.sort_by { |(at, seq), index| [ at, seq, index ] }.map(&:first)
    held = opening
    ordered = []
    while (leg = waiting.shift)
      bought = []
      if dateless?(leg) && held + change(leg) < -SHARE_RESIDUE
        bought, waiting = waiting.partition { |other| change(other).positive? && day_of(other) <= day_of(leg) }
      end
      ordered.push(*bought, leg)
      held += [ *bought, leg ].sum { |one| change(one) }
    end
    ordered
  end

  def self.change((_, _, side, shares)) = side.to_s == "buy" ? shares.to_d : -shares.to_d

  def self.dateless?((at, *)) = at == at.beginning_of_day

  def self.day_of(leg) = dateless?(leg) ? leg.first.to_date : LocalDay.of(leg.first)
  private_class_method :change, :dateless?, :day_of

  # Whether its trades account for every share it holds.
  def fully_recorded? = (shares - shares_from_trades).abs < SHARE_RESIDUE

  # Undoing the sale that closed it would leave two holdings of what was bought again since.
  def reopens_beside_another?
    closed? && !asset.asset_type_fixed_income? && shares_from_trades.positive? && portfolio.positions.open.exists?(asset_id: asset_id)
  end

  # Why its trades cannot stay as they are now, or nil.
  def refusal
    return :leaves_negative if oversold?

    :bought_again if reopens_beside_another?
  end

  # After a trade is added, edited or discarded the position is re-derived from
  # its trades rather than adjusted in place, so the two agree by construction.
  def resync_from_trades!
    recalculate_avg_cost!

    remaining = shares_from_trades
    if remaining.zero?
      update!(status: :closed, shares: remaining, closed_at: (closed_at if closed?) || Time.current)
    else
      update!(shares: remaining, status: :open, closed_at: nil)
    end
  end

  private

  def holding_exits = Trading::Domain::HoldingExits.new(self)

  # A sale takes shares out at the average they carry and leaves it as it is;
  # a buy averages against what is still held. Sold out, the next buy starts over.
  def running_avg_cost(kept_trades, target_currency)
    held = 0.to_d
    cost = 0.to_d
    self.class.in_order(kept_trades.map { |t| [ t.executed_at, t.id.to_i, t.side, t.shares, t ] }).each do |*, trade|
      shares = trade.shares.to_d
      if trade.side.to_s == "buy"
        price = trade.price_per_share.to_d * Trading::Domain::ExecutionRate.multiplier(trade: trade, target: target_currency)
        cost = ((held * cost) + (shares * price)) / (held + shares)
        held += shares
      else
        held = [ held - shares, 0 ].max
      end
    end
    cost
  end
end
