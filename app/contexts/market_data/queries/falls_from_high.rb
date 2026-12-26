module MarketData
  module Queries
    # Public read API (ADR-002): asset id => how far its price is below its highest
    # close of the year. An asset with little history has no high to speak of.
    class FallsFromHigh
      WINDOW = 1.year
      MIN_CLOSES = 60

      def self.call(assets, today: Date.current)
        highs = AssetPriceHistory.where(asset_id: assets.map(&:id), interval: "1d", date: (today - WINDOW)..today)
                                 .group(:asset_id).having("COUNT(*) >= ?", MIN_CLOSES).maximum(:close)

        assets.to_h { |asset| [ asset.id, Domain::FallFromHigh.for(price: asset.current_price, high: highs[asset.id]) ] }.compact
      end
    end
  end
end
