module Trading
  module Domain
    # Time-weighted return: what the portfolio earned, with the effect of
    # putting money in or taking it out removed.
    #
    # D12 is the reason this exists. PeriodReturnsCalculator diffs today's
    # total against an older snapshot, so a deposit makes the "return" rise
    # while nothing performed better. Comparing that against CETES would state
    # a falsehood on the one screen whose entire job is "did this beat doing
    # nothing".
    #
    # Each day is its own sub-period, chained by multiplication, so a day that
    # doubles the portfolio and a day that halves it cancel out — which is what
    # "time-weighted" means and what a plain start-to-end diff cannot express.
    class TimeWeightedReturn
      Period = Data.define(:date, :value)

      def initialize(portfolio, currency: nil)
        @portfolio = portfolio
        @currency  = currency || portfolio.user.preferred_currency
        @flows     = ExternalFlows.new(portfolio, currency: @currency)
      end

      # Percent for the whole range, not annualized: the screen compares
      # periods of the same length against each other.
      # nil below two periods: a return that cannot be measured is unknown, not flat (ADR-021).
      def between(from:, to: Date.current)
        periods = periods_in(from, to)
        return nil if periods.size < 2

        flows = @flows.by_date(periods.first.date.tomorrow..periods.last.date)

        growth = periods.each_cons(2).reduce(1.0) do |acc, (previous, current)|
          acc * (1 + sub_period_return(previous, current, flows))
        end

        ((growth - 1) * 100).to_f
      end

      private

      # The flow is already inside `current.value` — the snapshot was taken at
      # the end of the day, after the trade. Removing it leaves what the market
      # did, measured against the capital that was actually at risk.
      #
      # A sub-period that starts from nothing has no capital at risk and no
      # return to speak of: the first deposit is not a gain.
      #
      # Where days in between have no valuation, the money that came in is at risk
      # only for the days it was there. Over a single day that is nothing. What went
      # out was at risk before it left, so it never shrinks the base.
      def sub_period_return(previous, current, flows)
        inside = (previous.date.tomorrow..current.date).index_with { |date| flows[date] }
        length = (current.date - previous.date).to_i
        at_risk = previous.value + inside.sum { |date, flow| [ flow, 0 ].max * (current.date - date).to_i / length }
        return 0.0 unless previous.value.positive?

        (current.value - inside.values.sum - previous.value) / at_risk
      end

      def periods_in(from, to)
        snapshots = @portfolio.snapshots.current.where(date: from..to).order(:date).to_a
        snapshots.map { |snapshot| Period.new(date: snapshot.date, value: value_of(snapshot)) }
      end

      # ADR-009: a past snapshot is worth what it was worth on its own date,
      # not what today's rate would make of it.
      def value_of(snapshot)
        @portfolio.convert(snapshot.total_value, from: snapshot.currency, to: @currency, at_date: snapshot.date)
      end
    end
  end
end
