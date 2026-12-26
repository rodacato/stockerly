module Trading
  module Domain
    # A gain in dollars and in pesos, and which way the dollar moved the second one.
    class Outcome < Data.define(:usd, :mxn, :dollar)
      NOTICEABLE = 0.05

      def self.for(portfolio, usd:, mxn:)
        moved = mxn - portfolio.convert(usd, from: "USD", to: "MXN")
        dollar = (moved.negative? ? :cheaper : :dearer) if moved.abs > mxn.abs * NOTICEABLE
        new(usd: usd, mxn: mxn, dollar: dollar)
      end
    end
  end
end
