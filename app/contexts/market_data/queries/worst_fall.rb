module MarketData
  module Queries
    # Public read API (ADR-002): the deepest fall, from a high to a later low, in
    # the closes of the last year, in percent. nil with too little history.
    class WorstFall
      def self.call(asset, today: Date.current)
        closes = PriceSeries.for(asset).between(today - FallsFromHigh::WINDOW, today).pluck(:close)
        return nil if closes.size < FallsFromHigh::MIN_CLOSES

        high = closes.first
        closes.map { |close| (high = [ high, close ].max).zero? ? 0 : (high - close) / high * 100 }.max
      end
    end
  end
end
