module Trading
  module Handlers
    # A split found while he only followed the asset waits for his first trade of it. Not async: a
    # second trade typed meanwhile would be saved in the old shares and never adjusted.
    class ApplyKnownSplits
      def self.call(_event)
        MarketData::Queries::KnownSplits.call(asset_ids: Position.distinct.pluck(:asset_id)).each do |split|
          AdjustPositionsOnSplit.call(split) unless SplitAdjustment.exists?(split.slice(:asset_id, :ex_date))
        end
      end
    end
  end
end
