module Trading
  module Domain
    # An exit belongs to the holding (ADR-033): it ends with it, and comes back if
    # the sale that ended it was a mistake.
    class HoldingExits
      def initialize(position)
        @position = position
        @exits = position.portfolio.exit_prices.where(asset_id: position.asset_id)
      end

      def end!
        ended = @exits.to_a.reject { |exit_price| of_a_later_purchase?(exit_price) }
        @position.ended_exits = ended.map { |exit_price| exit_price.slice(*ExitPrice::MEMORY) }
        ended.each(&:destroy!)
      end

      def give_back!
        taken = @exits.pluck(:side)
        @position.ended_exits.reject { |memory| taken.include?(memory["side"]) }.each { |memory| @exits.create!(memory) }
        @position.ended_exits = []
      end

      private

      # A sale can be recorded after the next purchase was already confirmed, but not
      # after that purchase was uploaded: then it belongs to what was sold.
      def of_a_later_purchase?(exit_price)
        set_at = exit_price.set_at
        return false unless @position.portfolio.decisions.buy.exists?(asset_id: exit_price.asset_id, settled_at: set_at)

        trades = @position.trades.kept
        last_sale = trades.sells.maximum(:executed_at)
        last_sale.present? && set_at > last_sale && !trades.buys.exists?(executed_at: LocalDay.of(set_at).beginning_of_day..)
      end
    end
  end
end
