module Trading
  module Handlers
    # A trade can be recorded before Banxico is asked about its day, or before its key exists.
    # Runs after a trade, an import, a new key and every daily fix, and asks only if some day lacks its rate.
    class FillMissingRates
      def self.async? = true

      def self.call(event)
        # The refusal of the old key says nothing about the new one.
        GatewayChain.breaker_for("banxico").reset! if event.to_h[:provider_name] == "Banxico"

        from = [ trades.where(fx_rate_at_execution: nil).minimum(:executed_at)&.to_date, uncovered_peso_day ].compact.min
        fill_from(from) if from
        value_first_days_in_dollars
      end

      def self.fill_from(day)
        MarketData::UseCases::SyncFxHistory.call(from: day - MarketData::UseCases::SyncFxHistory::DEFAULT_LOOKBACK)
        UseCases::FillMissingRates.call
      end

      # A peso trade always carries its rate, 1, but stating it in dollars takes the one of its day.
      def self.uncovered_peso_day
        day = first_peso_day(trades)
        day if day && dollar_on(day).nil?
      end

      def self.first_peso_day(scope) = scope.where(currency: Domain::ExecutionRate::REFERENCE).minimum(:executed_at)&.to_date

      def self.trades = Trade.kept.where(executed_at: Domain::TradeDate::EARLIEST..)

      def self.dollar_on(day) = Domain::ExecutionRate.capture(currency: "USD", at_date: day)

      # Whoever brought the rate, a history that never had its first day is valued from there.
      # The nightly job only repeats days that already have a snapshot.
      def self.value_first_days_in_dollars
        Portfolio.joins(:user).where(users: { preferred_currency: "USD" }).find_each do |portfolio|
          day = first_peso_day(portfolio.trades.merge(trades))
          next if day.nil? || dollar_on(day).nil? || portfolio.snapshots.current.exists?(date: day)

          UseCases::RebuildSnapshots.call(portfolio: portfolio, from: day)
        end
      end

      private_class_method :fill_from, :uncovered_peso_day, :first_peso_day, :trades, :dollar_on, :value_first_days_in_dollars
    end
  end
end
