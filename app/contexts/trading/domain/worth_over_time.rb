module Trading
  module Domain
    # Two lines that start together: what the holdings were worth, and what had been put in, sales taken out.
    class WorthOverTime
      Point = Data.define(:date, :value, :contributed)

      def self.call(portfolio:, currency:, from: nil)
        days = portfolio.snapshots.current.where(date: from..Date.current).order(:date).to_a
        return [] if days.size < 2

        worth = ->(day) { portfolio.convert(day.total_value, from: day.currency, to: currency, at_date: day.date) }
        flows = ExternalFlows.new(portfolio, currency: currency).between_each(days.map(&:date))
        contributed = worth.(days.first)

        days.map do |day|
          contributed += flows[day.date]
          Point.new(date: day.date, value: worth.(day).to_f, contributed: contributed.to_f)
        end
      end
    end
  end
end
