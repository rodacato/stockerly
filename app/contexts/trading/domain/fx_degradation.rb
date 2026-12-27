module Trading
  module Domain
    # Incomplete valuations are absent; a missing rate is told apart from a missing price.
    class FxDegradation
      def initialize
        @degraded = false
      end

      def degraded?
        @degraded
      end

      def figure(fallback = nil)
        yield
      rescue MissingFxRate
        @degraded = true
        fallback
      rescue MissingPrice
        fallback
      end
    end
  end
end
