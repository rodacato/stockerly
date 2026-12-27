module Trading
  module Domain
    # Two lines that start together: what the holdings were worth, and what had been put in, sales taken out.
    class WorthOverTime
      Point = Data.define(:date, :value, :contributed)

      def self.call(portfolio:, currency:, from: nil) = new(portfolio, currency).points(from)

      def initialize(portfolio, currency)
        @portfolio = portfolio
        @currency = currency
      end

      def points(from)
        days = @portfolio.snapshots.where(date: from..Date.current).order(:date).to_a
        return [] if days.size < 2

        flows = ExternalFlows.new(@portfolio, currency: @currency).by_date(days.first.date..days.last.date).sort
        contributed = worth(days.first)
        flows = flows.drop_while { |date, _| date <= days.first.date }

        days.map do |day|
          contributed += flows.shift.last while flows.any? && flows.first.first <= day.date
          Point.new(date: day.date, value: worth(day).to_f, contributed: contributed.to_f)
        end
      end

      private

      def worth(day) = @portfolio.convert(day.total_value, from: day.currency, to: @currency, at_date: day.date)
    end
  end
end
