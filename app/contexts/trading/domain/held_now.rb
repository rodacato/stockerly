module Trading
  module Domain
    # Each open holding with its part of the whole, the largest first. With a price or a
    # rate missing there is no whole to be a part of, so the parts are left out.
    class HeldNow
      Row = Data.define(:asset, :shares, :worth, :gain, :share)

      def self.call(portfolio:, positions:)
        parts = FxDegradation.new.figure({}) { parts_of(portfolio, positions) }

        positions.map { |position| Row.new(asset: position.asset, shares: position.shares, worth: position.market_value, gain: position.total_gain, share: parts[position.id]) }
                 .sort_by { |row| [ -(row.share || 0), row.asset.symbol ] }
      end

      def self.parts_of(_portfolio, positions)
        worth = positions.to_h { |position| [ position.id, PositionBreakdown.new(position, currency: "USD").market_value ] }
        total = worth.values.sum
        total.positive? ? worth.transform_values { |amount| amount / total * 100 } : {}
      end
      private_class_method :parts_of
    end
  end
end
