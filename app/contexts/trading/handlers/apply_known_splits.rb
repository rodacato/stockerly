module Trading
  module Handlers
    # A split found while he only followed the asset waits here for his first trade of it.
    class ApplyKnownSplits
      def self.async? = true

      def self.call(_event)
        MarketData::Queries::KnownSplits.call(asset_ids: Position.distinct.pluck(:asset_id)).each do |split|
          AdjustPositionsOnSplit.call(split) unless SplitAdjustment.exists?(split.slice(:asset_id, :ex_date))
        end
      end
    end
  end
end
