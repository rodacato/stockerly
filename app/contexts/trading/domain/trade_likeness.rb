module Trading
  module Domain
    # Whether a saved trade is the one a file names, when their ids say nothing: the same
    # shares at a price within a rounded cent, or the same amount, which a split leaves as it was.
    class TradeLikeness
      CENT = BigDecimal("0.01")
      SAVED_PRICE_STEP = BigDecimal("0.0001")

      # Takes the match out of the list, so two equal purchases in a day stay two.
      def self.take(saved, asset_id:, side:, at:, shares:, price:, amount: shares * price)
        alike = saved.select do |trade|
          trade.asset_id == asset_id && trade.side == side && (same_terms?(trade, shares, price) || same_amount?(trade, amount))
        end
        found = alike.find { |trade| trade.executed_at.to_date == at.to_date } || alike.find { |trade| same_day?(trade.executed_at, at) }
        found && saved.delete(found)
      end

      def self.same_terms?(trade, shares, price)
        (trade.shares - shares).abs <= Position::SHARE_RESIDUE && (trade.price_per_share - price).abs <= CENT / 2
      end

      def self.same_amount?(trade, amount)
        ((trade.shares * trade.price_per_share) - amount).abs <= (CENT * 2) + (trade.shares * SAVED_PRICE_STEP / 2).clamp(0, amount * CENT)
      end

      # One saved with only its date sits at midnight UTC, which is the day before in Mexico,
      # so its date may be either day of the other. Two with an hour are compared in Mexico.
      def self.same_day?(one, other)
        dated, timed = [ one, other ].partition { |at| at == at.beginning_of_day }
        return LocalDay.of(one) == LocalDay.of(other) if dated.empty?

        timed.any? && [ timed.first.to_date, LocalDay.of(timed.first) ].include?(dated.first.to_date)
      end
      private_class_method :same_terms?, :same_amount?, :same_day?
    end
  end
end
