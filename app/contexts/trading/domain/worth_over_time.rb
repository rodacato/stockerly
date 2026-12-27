module Trading
  module Domain
    # Two lines that start together: what the holdings were worth, and what had been put in, sales taken out.
    # A day valued before a trade that belongs to it was saved is left out: the two lines would disagree about it.
    class WorthOverTime
      Point = Data.define(:date, :value, :contributed)

      def self.call(portfolio:, currency:, from: nil) = new(portfolio, currency).points(from)

      def initialize(portfolio, currency)
        @portfolio = portfolio
        @currency = currency
      end

      def points(from)
        days = current(@portfolio.snapshots.where(date: from..Date.current).order(:date).to_a)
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

      def current(days)
        saved = @portfolio.trades.order(:executed_at).pluck(:executed_at, :updated_at)
        latest = nil

        days.select do |day|
          latest = [ latest, saved.shift.last ].compact.max while saved.any? && saved.first.first.to_date <= day.date
          latest.nil? || latest <= day.updated_at
        end
      end

      def worth(day) = @portfolio.convert(day.total_value, from: day.currency, to: @currency, at_date: day.date)
    end
  end
end
