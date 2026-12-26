module Trading
  module Handlers
    class WatchExitPricesOnPriceUpdate
      def self.async? = true

      def self.call(event)
        asset_id, price = event.is_a?(Hash) ? event.values_at(:asset_id, :new_price) : [ event.asset_id, event.new_price ]

        UseCases::WatchExitPrices.call(asset_id: asset_id, price: price)
      end
    end
  end
end
