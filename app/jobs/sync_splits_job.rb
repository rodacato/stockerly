# Syncs splits for the assets held lately or followed, from whichever source serves the
# asset's market: Alpaca for US, the yfinance bridge for the BMV (#312).
# Publishes Trading::Events::SplitDetected so positions are adjusted.
class SyncSplitsJob < ApplicationJob
  include PausableSync
  include SyncLogging

  queue_as :default

  def perform
    detected = 0
    unreachable = []
    held, followed = assets_to_check
    # Held first: a source that runs out of calls leaves the others for the next day.
    assets = held + followed

    assets.each do |asset|
      result = chain_for(asset).fetch_splits(asset.gateway_symbols)
      if result.failure?
        unreachable << asset.symbol
        next
      end

      result.value!.each do |data|
        split = asset.stock_splits.find_or_initialize_by(ex_date: data[:date])
        if split.new_record?
          next unless store(split, ratio_from: data[:denominator], ratio_to: data[:numerator])

          detected += 1
        end
        announce(split)
      end
    end

    report("Splits Sync", "#{detected} new splits detected", unreachable: unreachable, total: assets.size)
  end

  private

  def assets_to_check
    held = Position.held_lately.select(:asset_id)
    listed = Asset.where(asset_type: %i[stock etf])
    [ listed.where(id: held).to_a, listed.syncing.where(id: WatchlistItem.select(:asset_id)).where.not(id: held).to_a ]
  end

  # Together, or a run cut short would leave a price in the old shares for good.
  def store(split, ratios)
    StockSplit.transaction do
      split.update(ratios) && restate_followed_price(split, old_price: restate_price(split.asset, split))
    end
  end

  # Until it is applied, in case the event was lost.
  def announce(split)
    return if SplitAdjustment.exists?(asset_id: split.asset_id, ex_date: split.ex_date)

    EventBus.publish(Trading::Events::SplitDetected.new(
      asset_id: split.asset_id, ex_date: split.ex_date, ratio_from: split.ratio_from, ratio_to: split.ratio_to
    ))
  end

  # Until the market opens the last price is in the old shares, and the holding is about to be in the new ones.
  def restate_price(asset, split)
    before = Asset.where(id: asset.id, price_updated_at: ...split.ex_date.beginning_of_day)
    before.update_all([ "current_price = current_price * ? / ?", split.ratio_from, split.ratio_to ]).positive? # rubocop:disable Rails/SkipsModelValidations -- in one statement, so a price that just arrived is never overwritten
  end

  # "Desde que la sigues" compares it with today's price. While the asset still had its old price, so did whoever began to follow it.
  def restate_followed_price(split, old_price:)
    items = WatchlistItem.where(asset_id: split.asset_id)
    items = items.where(created_at: ...split.ex_date.beginning_of_day) unless old_price
    items.update_all([ "entry_price = entry_price * ? / ?", split.ratio_from, split.ratio_to ]) # rubocop:disable Rails/SkipsModelValidations -- one figure, no rule to check
    true
  end

  def chain_for(asset)
    GatewayChain.for_capability(:splits, market: asset.market, asset_type: asset.asset_type)
  end
end
