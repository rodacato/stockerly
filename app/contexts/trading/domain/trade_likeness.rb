module Trading
  module Domain
    # Whether a saved trade is the one a file names, when their ids say nothing. By amount,
    # which a split leaves as it was, within what a price printed in cents can hide.
    class TradeLikeness
      HALF_CENT = BigDecimal("0.005")
      SAVED_PRICE_STEP = BigDecimal("0.0001")

      # Takes the match out of the list, so two equal purchases in a day stay two.
      def self.take(saved, asset_id:, side:, on:, shares:, price:)
        alike = saved.select { |trade| trade.asset_id == asset_id && trade.side == side && amount_fits?(trade, shares, price) }
        found = alike.find { |trade| trade.executed_at.to_date == on } || alike.find { |trade| timed?(trade) && LocalDay.of(trade.executed_at) == on }
        found && saved.delete(found)
      end

      def self.amount_fits?(trade, shares, price)
        drift = ((trade.shares * trade.price_per_share) - (shares * price)).abs
        drift <= ([ shares * HALF_CENT, trade.shares * SAVED_PRICE_STEP ].max + (HALF_CENT * 4))
      end

      # A trade saved with only its date sits at midnight UTC, which is the day before in Mexico.
      def self.timed?(trade) = trade.executed_at != trade.executed_at.beginning_of_day
      private_class_method :amount_fits?, :timed?
    end
  end
end
