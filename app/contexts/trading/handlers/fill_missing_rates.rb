module Trading
  module Handlers
    # A trade can be recorded before Banxico is asked about its day, or before its key exists.
    # Runs after a trade, an import, a new key and every daily fix, and asks only if some rate is missing.
    class FillMissingRates
      def self.async? = true

      def self.call(_event)
        first = Trade.kept.where(fx_rate_at_execution: nil).minimum(:executed_at)
        return unless first

        MarketData::UseCases::SyncFxHistory.call(from: first.to_date - MarketData::UseCases::SyncFxHistory::DEFAULT_LOOKBACK)
        UseCases::FillMissingRates.call
      end
    end
  end
end
