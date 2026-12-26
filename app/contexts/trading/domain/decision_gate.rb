module Trading
  module Domain
    # What stops a decision before anything is written: a holding that is not
    # there, or a price too old to decide with (ADR-033).
    class DecisionGate
      def self.refusal(portfolio:, asset:)
        return :not_held unless portfolio.open_positions.exists?(asset: asset)

        :stale_price unless asset.current_price && QuoteFreshness.current?(asset)
      end
    end
  end
end
