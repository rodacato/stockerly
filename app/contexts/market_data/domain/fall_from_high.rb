module MarketData
  module Domain
    # @api public — read by Trading (ADR-002 read API)
    class FallFromHigh
      BANDS = { near: 3, mild: 10, sharp: 20 }.freeze

      Reading = Data.define(:percent, :band)

      def self.for(price:, high:)
        return nil if price.blank? || high.blank? || !high.to_d.positive?

        percent = [ (high.to_d - price.to_d) / high.to_d * 100, 0.to_d ].max
        band = BANDS.find { |_, limit| percent < limit }&.first || :deep
        Reading.new(percent: percent, band: band)
      end
    end
  end
end
