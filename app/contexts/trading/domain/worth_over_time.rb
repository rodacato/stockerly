module Trading
  module Domain
    # Two lines that start together: what the holdings were worth, and what had been put in, sales taken out.
    class WorthOverTime
      Point = Data.define(:date, :value, :contributed)

      def self.call(portfolio:, currency:, from: nil)
        snapshots = portfolio.snapshots.where(date: from..Date.current).order(:date).to_a
        return [] if snapshots.size < 2

        worth = ->(snapshot) { portfolio.convert(snapshot.total_value, from: snapshot.currency, to: currency, at_date: snapshot.date) }
        flows = ExternalFlows.new(portfolio, currency: currency).by_date(snapshots.first.date..snapshots.last.date)
        contributed = worth.(snapshots.first)

        snapshots.each_with_index.map do |snapshot, index|
          contributed += flows[snapshot.date] unless index.zero?
          Point.new(date: snapshot.date, value: worth.(snapshot).to_f, contributed: contributed.to_f)
        end
      end
    end
  end
end
