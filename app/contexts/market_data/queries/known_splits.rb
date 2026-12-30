module MarketData
  module Queries
    # The splits stored for some assets, oldest first, as plain facts.
    class KnownSplits
      def self.call(asset_ids:)
        StockSplit.where(asset_id: asset_ids).order(:ex_date).map { |split| split.slice(:asset_id, :ex_date, :ratio_from, :ratio_to).symbolize_keys }
      end
    end
  end
end
