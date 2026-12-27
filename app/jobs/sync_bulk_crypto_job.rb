# Fetches prices for multiple crypto assets in a single CoinGecko API call,
# updates each Asset record, and publishes MarketData::Events::AssetPriceUpdated events.
class SyncBulkCryptoJob < ApplicationJob
  include PausableSync
  include SyncLogging

  queue_as :default


  def perform(asset_ids)
    assets = Asset.where(id: asset_ids, sync_status: :active).index_by(&:symbol)
    return if assets.empty?

    result = breaker.call { MarketData::Gateways::CoingeckoGateway.new.fetch_bulk_prices(assets.keys) }

    if result.success?
      update_assets(assets, result.value!)
      priced = result.value!.pluck(:symbol)
      report("Bulk Crypto Sync", "#{priced.size} assets", unreachable: assets.keys - priced, total: assets.size)
    elsif result.failure[0] == :rate_limited || result.failure[0] == :circuit_open
      log_sync_failure("Bulk Crypto Sync", result.failure[1], severity: :warning)
    else
      log_sync_failure("Bulk Crypto Sync", result.failure[1])
    end
  end

  private

  def breaker
    GatewayChain.breaker_for("crypto")
  end

  def update_assets(assets_by_symbol, results)
    results.each do |data|
      asset = assets_by_symbol[data[:symbol]]
      next unless asset

      old_price = asset.current_price

      asset.update!(
        current_price: data[:price],
        market_cap: data[:market_cap] || asset.market_cap,
        price_updated_at: Time.current,
        last_synced_at: Time.current,
        last_sync_error: nil
      )

      next unless price_changed?(old_price, data[:price])

      EventBus.publish(MarketData::Events::AssetPriceUpdated.new(
        asset_id: asset.id,
        symbol: asset.symbol,
        old_price: (old_price || 0).to_s,
        new_price: data[:price].to_s,
        source: data[:source] || MarketData::Gateways::CoingeckoGateway.source_id
      ))
    end
  end

  def price_changed?(old_price, new_price)
    old_price.nil? || old_price.to_d != new_price.to_d
  end
end
