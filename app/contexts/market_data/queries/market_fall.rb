module MarketData
  module Queries
    # Public read API (ADR-002): how far the S&P 500 is below its high of the year,
    # or nil when its last close is too old to speak for today.
    class MarketFall
      SYMBOL = "SPX".freeze
      WINDOW = 1.year
      STALE_AFTER = 5.days

      Reading = Data.define(:percent, :band, :as_of)

      def self.call(today: Date.current)
        closes = MarketIndexHistory.joins(:market_index).where(market_indices: { symbol: SYMBOL }, interval: "1d")
                                   .where(date: (today - WINDOW)..today)
        as_of, latest = closes.order(date: :desc).limit(1).pick(:date, :close_value)
        return nil if as_of.nil? || as_of < today - STALE_AFTER

        fall = Domain::FallFromHigh.for(price: latest, high: closes.maximum(:close_value))
        Reading.new(percent: fall.percent, band: fall.band, as_of: as_of)
      end
    end
  end
end
