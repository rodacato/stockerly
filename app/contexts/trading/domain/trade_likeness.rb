module Trading
  module Domain
    # Whether a saved trade is the one a file names, when their ids say nothing. By amount,
    # which a split leaves as it was, within what a price rounded to cents can hide.
    class TradeLikeness
      CENT = BigDecimal("0.01")
      SAVED_PRICE_STEP = BigDecimal("0.0001")

      # Takes the match out of the list, so two equal purchases in a day stay two.
      def self.take(saved, asset_id:, side:, at:, shares:, price:, amount: nil)
        alike = saved.select { |trade| trade.asset_id == asset_id && trade.side == side && amount_fits?(trade, shares, price, amount) }
        found = alike.find { |trade| trade.executed_at.to_date == at.to_date } || alike.find { |trade| same_day?(trade.executed_at, at) }
        found && saved.delete(found)
      end

      # An amount the file prints is exact; one worked out from a rounded price is not.
      def self.amount_fits?(trade, shares, price, printed)
        saved = trade.shares * trade.price_per_share
        worked_out = shares * price
        exact = (CENT * 2) + hideable(trade.shares * SAVED_PRICE_STEP / 2, trade, shares, worked_out)
        return [ printed, worked_out ].any? { |amount| (saved - amount).abs <= exact } if printed

        (saved - worked_out).abs <= exact + rounding(trade, shares, price)
      end

      def self.rounding(trade, shares, price)
        hidden = [ [ shares, price ], [ trade.shares, trade.price_per_share ] ].map { |count, each| each == each.round(2) ? count * CENT / 2 : 0 }.max
        hideable(hidden, trade, shares, shares * price)
      end

      # With other shares it could be another purchase, so then it may hide 1% at most.
      def self.hideable(difference, trade, shares, amount)
        (trade.shares - shares).abs <= Position::SHARE_RESIDUE ? difference : [ difference, amount * CENT ].min
      end

      # One saved with only its date sits at midnight UTC, which is the day before in Mexico,
      # so its date may be either day of the other. Two with an hour are compared in Mexico.
      def self.same_day?(one, other)
        dated, timed = [ one, other ].partition { |at| at == at.beginning_of_day }
        return LocalDay.of(one) == LocalDay.of(other) if dated.empty?

        timed.any? && [ timed.first.to_date, LocalDay.of(timed.first) ].include?(dated.first.to_date)
      end
      private_class_method :amount_fits?, :rounding, :hideable, :same_day?
    end
  end
end
