module MarketData
  module Queries
    # Public read API: what holding CETES over a period would have returned,
    # rolling into a new auction each time the term matures.
    #
    # ADR-002: Trading asks this rather than reaching into CetesRateHistory.
    # Returns nil when the period has no rate to start from — the screen says
    # it cannot compare rather than inventing a benchmark to lose against.
    class CetesReinvestedReturn
      def self.call(term: "28", from:, to: Date.current)
        return nil if term.to_i <= 0 || from >= to

        growth = growth(term.to_i, from, to) { |date| CetesRateHistory.rate_on(term: term, date: date) }
        growth && ((growth - 1) * 100).to_f
      end

      # date => what one peso put in that day has become, nil where a rate is
      # missing. One query, however many dates.
      def self.growth_from(dates, term: "28", to: Date.current)
        rates = CetesRateHistory.for_term(term).where(auction_date: ..to).order(auction_date: :desc).pluck(:auction_date, :yield_rate)

        dates.index_with do |from|
          growth(term.to_i, from, to) { |date| rates.bsearch { |auction, _| auction <= date }&.last }
        end
      end

      def self.growth(days, from, to)
        total = BigDecimal("1")
        cursor = from

        while cursor < to
          rate = yield(cursor)
          return nil if rate.nil?

          rolls_on = [ cursor + days, to ].min
          total *= 1 + Domain::YieldCalculator.period_return(annual_yield: rate, days: (rolls_on - cursor).to_i)
          cursor = rolls_on
        end

        total
      end
      private_class_method :growth
    end
  end
end
