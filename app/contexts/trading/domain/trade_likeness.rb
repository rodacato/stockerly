module Trading
  module Domain
    # Whether a saved trade is the one a file names, when their ids say nothing. By amount,
    # which a split leaves as it was, within what a price rounded to cents can hide.
    class TradeLikeness
      CENT = BigDecimal("0.01")
      SAVED_PRICE_STEP = BigDecimal("0.0001")
      PRINTED_SHARES = BigDecimal("0.000001")
      # A broker may date a trade when it settles, and a weekend can fall in between.
      DAYS_APART = 3

      # Takes the match out of the list, so two equal purchases in a day stay two.
      def self.take(saved, asset_id:, side:, at:, shares:, price:, amount: nil)
        alike = saved.select { |trade| trade.asset_id == asset_id && trade.side == side && amount_fits?(trade, shares, price, amount) }
        found = alike.find { |trade| trade.executed_at.to_date == at.to_date } || alike.find { |trade| same_day?(trade.executed_at, at) }
        found && saved.delete(found)
      end

      # One typed by hand that day which agrees with the file in the shares, or in the price, but not
      # in both. Of several, the one that differs least.
      def self.take_other_price(saved, shares:, price:, **look)
        take_nearest(saved, ->(trade) { (trade.price_per_share - price).abs }, **look) { |trade| that_day?(trade, look[:at]) && same_shares?(trade.shares, shares) }
      end

      def self.take_other_shares(saved, shares:, price:, currency:, **look)
        take_nearest(saved, ->(trade) { (trade.shares - shares).abs }, **look) do |trade|
          that_day?(trade, look[:at]) && trade.currency == currency && same_price?(trade.price_per_share, price)
        end
      end

      # The same shares at the same price, typed with a day close to the one of the file.
      def self.take_other_day(saved, shares:, price:, currency:, **look)
        apart = ->(trade) { (trade.executed_at.to_date - look[:at].to_date).abs }
        take_nearest(saved, apart, **look) do |trade|
          apart.call(trade) <= DAYS_APART && trade.currency == currency && same_shares?(trade.shares, shares) && same_price?(trade.price_per_share, price)
        end
      end

      def self.take_nearest(saved, distance, asset_id:, side:, at:)
        typed = saved.select { |trade| trade.external_id.blank? && trade.asset_id == asset_id && trade.side == side && yield(trade) }
        found = typed.min_by { |trade| [ trade.executed_at.to_date == at.to_date ? 0 : 1, distance.call(trade) ] }
        found && saved.delete(found)
      end

      def self.that_day?(trade, at) = trade.executed_at.to_date == at.to_date || same_day?(trade.executed_at, at)

      def self.same_price?(one, other) = (one - other).abs <= [ CENT, other * CENT ].min

      def self.same_shares?(one, other) = (one - other).abs <= [ Position::SHARE_RESIDUE, other * PRINTED_SHARES ].max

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
      private_class_method :take_nearest, :that_day?, :same_price?, :amount_fits?, :rounding, :hideable, :same_day?
    end
  end
end
