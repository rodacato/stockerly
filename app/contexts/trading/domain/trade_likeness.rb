module Trading
  module Domain
    # Whether a saved trade is the one a file names, when their ids say nothing. By amount,
    # which a split leaves as it was, within what a price printed in cents can hide.
    class TradeLikeness
      HALF_CENT = BigDecimal("0.005")
      SAVED_PRICE_STEP = BigDecimal("0.0001")
      MOST = BigDecimal("0.01")

      # Takes the match out of the list, so two equal purchases in a day stay two.
      def self.take(saved, asset_id:, side:, at:, shares:, price:)
        alike = saved.select { |trade| trade.asset_id == asset_id && trade.side == side && amount_fits?(trade, shares, price) }
        found = alike.find { |trade| trade.executed_at.to_date == at.to_date } || alike.find { |trade| (days(trade.executed_at) & days(at)).any? }
        found && saved.delete(found)
      end

      def self.amount_fits?(trade, shares, price)
        amount = shares * price
        rounding = [ shares * HALF_CENT, trade.shares * SAVED_PRICE_STEP ].max
        ((trade.shares * trade.price_per_share) - amount).abs <= [ rounding, amount * MOST ].min + (HALF_CENT * 4)
      end

      # One saved with only its date sits at midnight UTC, which is the day before in Mexico.
      def self.days(at) = at == at.beginning_of_day ? [ at.to_date ] : [ at.to_date, LocalDay.of(at) ]
      private_class_method :amount_fits?, :days
    end
  end
end
