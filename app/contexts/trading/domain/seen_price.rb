module Trading
  module Domain
    # The price on screen when an exit was typed: it says which side he meant, even if the market moved since.
    # A form shown again has a newer price, but an exit left as it was still belongs to the first one.
    class SeenPrice
      FIELDS = %i[seen_price kept_exit kept_price].freeze

      def self.parse(typed, asset)
        exit_price = TypedPrice.parse(typed[:exit_price])
        untouched = exit_price && exit_price == TypedPrice.parse(typed[:kept_exit])
        seen = TypedPrice.parse(untouched ? typed[:kept_price] : typed[:seen_price])
        seen&.positive? ? seen : asset.current_price
      end
    end
  end
end
