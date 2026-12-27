module Trading
  module Domain
    # The price on screen when an exit was typed: it says which side he meant, even if the market moved since.
    class SeenPrice
      def self.parse(text, asset)
        seen = TypedPrice.parse(text)
        seen&.positive? ? seen : asset.current_price
      end
    end
  end
end
