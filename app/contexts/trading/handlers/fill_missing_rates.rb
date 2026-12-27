module Trading
  module Handlers
    # A trade can be recorded before Banxico is asked about its day, or before its key exists.
    # Runs after a trade, an import, a new key and every daily fix, and asks only if some day lacks its rate.
    class FillMissingRates
      def self.async? = true

      def self.call(event)
        # The refusal of the old key says nothing about the new one.
        GatewayChain.breaker_for("banxico").reset! if event.to_h[:provider_name] == "Banxico"

        peso_day = uncovered_peso_day
        from = [ trades.where(fx_rate_at_execution: nil).minimum(:executed_at)&.to_date, peso_day ].compact.min
        return unless from

        MarketData::UseCases::SyncFxHistory.call(from: from - MarketData::UseCases::SyncFxHistory::DEFAULT_LOOKBACK)
        UseCases::FillMissingRates.call
        rebuild_from(peso_day) if peso_day && dollar_on(peso_day)
      end

      # A peso trade always carries its rate, 1, but stating it in dollars takes the one of its day.
      def self.uncovered_peso_day
        day = trades.where(currency: Domain::ExecutionRate::REFERENCE).minimum(:executed_at)&.to_date
        day if day && dollar_on(day).nil?
      end

      def self.trades = Trade.kept.where(executed_at: Domain::TradeDate::EARLIEST..)

      def self.dollar_on(day) = Domain::ExecutionRate.capture(currency: "USD", at_date: day)

      def self.rebuild_from(day)
        Portfolio.find_each { |portfolio| UseCases::RebuildSnapshots.call(portfolio: portfolio, from: day) }
      end

      private_class_method :uncovered_peso_day, :trades, :dollar_on, :rebuild_from
    end
  end
end
