# Syncs dividends for the assets a portfolio has held recently, from whichever
# source serves the asset's market: Alpaca for US, the yfinance bridge for the
# BMV (#312).
class SyncDividendsJob < ApplicationJob
  include PausableSync
  include SyncLogging

  queue_as :default

  def perform
    asset_count = 0
    dividend_count = 0
    unreachable = []
    assets = assets_to_check.to_a

    assets.each do |asset|
      result = chain_for(asset).fetch_dividends(asset.gateway_symbols)
      if result.failure?
        unreachable << asset.symbol
        next
      end

      synced = sync_dividends_for(asset, result.value!)
      if synced > 0
        asset_count += 1
        dividend_count += synced
      end
    end

    EventBus.publish(MarketData::Events::DividendsSynced.new(
      asset_count: asset_count,
      dividend_count: dividend_count
    ))

    report("Dividends Sync", "#{dividend_count} dividends across #{asset_count} assets",
           unreachable: unreachable, total: assets.size)
  end

  private

  def chain_for(asset)
    GatewayChain.for_capability(:dividends, market: asset.market, asset_type: asset.asset_type)
  end

  def assets_to_check = Asset.where(id: Position.held_lately.select(:asset_id))

  def sync_dividends_for(asset, dividend_data)
    synced = 0

    dividend_data.each do |data|
      dividend = asset.dividends.find_or_initialize_by(ex_date: data[:ex_date])
      dividend.assign_attributes(
        amount_per_share: data[:amount_per_share],
        pay_date: data[:pay_date],
        currency: data[:currency] || asset.currency
      )

      changed = dividend.new_record? || dividend.changed?
      dividend.save!
      settle_payments(dividend, split_adjusted: data[:split_adjusted])
      synced += 1 if changed
    rescue ActiveRecord::RecordInvalid
      next
    end

    synced
  end

  # Whoever held the shares when the ex-date began is paid: buying that day is
  # too late, and selling it keeps the payment, held now or not. Reading the open position
  # instead got both directions wrong — it credited shares bought after the
  # ex-date, and paid nothing at all to a position since closed.
  # Settled again on every sync, because a trade can be noted, corrected or deleted long after.
  def settle_payments(dividend, split_adjusted:)
    portfolios_concerned(dividend).find_each do |portfolio|
      shares = entitled_shares(portfolio, dividend, split_adjusted)
      payment = DividendPayment.find_or_initialize_by(portfolio: portfolio, dividend: dividend)
      next payment.destroy unless shares > Position::SHARE_RESIDUE

      payment.update!(shares_held: shares, total_amount: shares * dividend.amount_per_share)
    rescue ActiveRecord::RecordNotUnique
      next
    end
  end

  # An amount is per share of its own day, unless the source already restated it for later splits.
  def entitled_shares(portfolio, dividend, split_adjusted)
    shares = portfolio.shares_held_on(dividend.asset, dividend.ex_date.yesterday)
    split_adjusted ? shares : shares / Trading::Domain::SplitsSince.new(dividend.asset, dividend.ex_date).ratio
  end

  # Whoever traded before it, and whoever was paid by a trade that is no longer there.
  def portfolios_concerned(dividend)
    traded = Trade.kept.where(asset: dividend.asset).where(executed_at: ...dividend.ex_date.beginning_of_day)
    Portfolio.where(id: traded.select(:portfolio_id)).or(Portfolio.where(id: dividend.dividend_payments.select(:portfolio_id)))
  end
end
