# Syncs splits for the assets held lately, from whichever source serves the
# asset's market: Alpaca for US, the yfinance bridge for the BMV (#312).
# Publishes Trading::Events::SplitDetected so positions are adjusted.
class SyncSplitsJob < ApplicationJob
  include PausableSync
  include SyncLogging

  queue_as :default

  def perform
    detected = 0
    unreachable = []
    assets = Asset.where(id: Position.held_lately.select(:asset_id)).to_a

    assets.each do |asset|
      result = chain_for(asset).fetch_splits(asset.gateway_symbols)
      if result.failure?
        unreachable << asset.symbol
        next
      end

      result.value!.each do |data|
        split = asset.stock_splits.find_or_initialize_by(ex_date: data[:date])
        next unless split.new_record?

        split.assign_attributes(
          ratio_from: data[:denominator],
          ratio_to: data[:numerator]
        )

        next unless split.save

        EventBus.publish(Trading::Events::SplitDetected.new(
          asset_id: asset.id,
          ex_date: split.ex_date,
          ratio_from: split.ratio_from,
          ratio_to: split.ratio_to
        ))
        restate_price(asset, split)
        detected += 1
      end
    end

    report("Splits Sync", "#{detected} new splits detected", unreachable: unreachable, total: assets.size)
  end

  private

  # Until the market opens the last price is in the old shares, and the holding is about to be in the new ones.
  def restate_price(asset, split)
    before = Asset.where(id: asset.id, price_updated_at: ...split.ex_date.beginning_of_day)
    before.update_all([ "current_price = current_price * ? / ?", split.ratio_from, split.ratio_to ]) # rubocop:disable Rails/SkipsModelValidations -- in one statement, so a price that just arrived is never overwritten
  end

  def chain_for(asset)
    GatewayChain.for_capability(:splits, market: asset.market, asset_type: asset.asset_type)
  end
end
