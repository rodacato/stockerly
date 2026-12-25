module MarketData
  module Queries
    # Public read API: what one symbol closed at on each of the given dates.
    #
    # A date with no session reads the last close before it. One whose last
    # close is more than STALE_DAYS older is left out of the answer, because
    # that close answers a different question (ADR-0023).
    class ClosesOnDates
      STALE_DAYS = 7

      def self.call(symbol:, dates:)
        dates = dates.uniq
        asset = Asset.find_by(symbol: symbol)
        return {} if asset.nil? || dates.empty?

        first, last = dates.minmax
        rows = PriceSeries.for(asset).between(first - STALE_DAYS, last).pluck(:date, :close)

        dates.each_with_object({}) do |date, closes|
          _, close = rows.reverse_each.find { |on, _| on <= date && on >= date - STALE_DAYS }
          closes[date] = close if close
        end
      end
    end
  end
end
