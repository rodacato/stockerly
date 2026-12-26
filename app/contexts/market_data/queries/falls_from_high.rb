module MarketData
  module Queries
    # Public read API (ADR-002): asset id => how far its price is below its highest
    # close of the year. An asset with little history has no high to speak of.
    class FallsFromHigh
      MIN_CLOSES = 60

      def self.call(assets, today: Date.current)
        highs = highs_of(assets, today)
        split = YearCloses.split_assets(assets, today: today)

        assets.to_h do |asset|
          high = split.include?(asset.id) && highs[asset.id] ? YearCloses.call(asset, today: today).max : highs[asset.id]
          [ asset.id, Domain::FallFromHigh.for(price: asset.current_price, high: high) ]
        end.compact
      end

      def self.highs_of(assets, today)
        AssetPriceHistory.where(asset_id: assets.map(&:id), interval: "1d", date: (today - YearCloses::WINDOW)..today)
                         .group(:asset_id).having("COUNT(*) >= ?", MIN_CLOSES).maximum(:close)
      end
      private_class_method :highs_of
    end
  end
end
