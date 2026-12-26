module Trading
  module Domain
    # What the portfolio is worth against the same money put into SPY on the
    # same days: each purchase buys SPY at that day's close, each sale sells it.
    #
    # Flows are stated in dollars at the rate of their own day, since that is
    # what they would have bought (ADR-009), and only the result is converted at
    # today's. One missing close makes the whole figure absent (ADR-0023).
    class SameCashComparison
      SYMBOL = "SPY"
      QUOTED_IN = "USD"

      Result = Data.define(:mine, :benchmark, :missing_on, :ran_out) do
        def initialize(mine: nil, benchmark: nil, missing_on: nil, ran_out: false) = super

        def available? = missing_on.nil? && !ran_out
        def difference = mine - benchmark
      end

      def self.call(portfolio:, currency:, market_value:)
        inception = portfolio.trades.kept.minimum(:executed_at)
        return nil if inception.nil? || market_value.nil?

        today = Date.current
        flows = ExternalFlows.new(portfolio, currency: QUOTED_IN).by_date(inception.to_date..today)
        dates = flows.keys.sort | [ today ]
        closes = MarketData::Queries::ClosesOnDates.call(symbol: SYMBOL, dates: dates)

        missing_on = dates.find { |date| closes[date].nil? }
        return Result.new(missing_on: missing_on) if missing_on

        units = flows.sum { |date, amount| amount / closes[date] }
        return Result.new(ran_out: true) unless units.positive?

        benchmark = portfolio.convert(units * closes[today], from: QUOTED_IN, to: currency)
        Result.new(mine: market_value, benchmark: benchmark)
      end
    end
  end
end
