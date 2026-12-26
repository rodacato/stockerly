module Trading
  module UseCases
    # The owner says he did it at the broker, or takes it back. Selling all of it
    # ends both exits; selling part, only the one that was reached. Buying starts
    # the exit written with the purchase, unless that side already has one.
    class SettleDecision < SimpleUseCase
      def call(portfolio:, decision_id:, done: true)
        decision = portfolio.decisions.where(kind: %i[sell buy]).find(decision_id)

        decision.with_lock do
          next if decision.settled_at.present? == done

          exits = portfolio.exit_prices.where(asset_id: decision.asset_id)
          decision.buy? ? settle_purchase(decision, exits, done) : settle_sale(decision, exits, done)
        end
        decision
      end

      private

      def settle_purchase(decision, exits, done)
        mine = exits.where(side: decision.exit_side)
        if !done
          mine.where(price: decision.exit_price, set_at: decision.settled_at).destroy_all
          decision.update!(settled_at: nil)
        else
          decision.update!(settled_at: Time.current)
          mine.create!(price: decision.exit_price, set_at: decision.settled_at) if decision.exit_price && mine.none?
        end
      end

      def settle_sale(decision, exits, done)
        return give_back(decision, exits) unless done

        ended = decision.part == "all" ? exits.where.not(set_at: later_purchases(decision)) : exits.crossed
        released = ended.map { |exit_price| exit_price.slice(*ExitPrice::MEMORY) }
        ended.destroy_all
        decision.update!(settled_at: Time.current, released_exits: released)
      end

      # What he bought after deciding to sell keeps the exit it came with.
      def later_purchases(sale)
        purchases = sale.portfolio.decisions.buy.where(asset_id: sale.asset_id, settled_at: sale.created_at..)
        purchases.select { |purchase| purchase.created_at > sale.created_at || bought_on(purchase)&.after?(LocalDay.of(sale.created_at)) }.map(&:settled_at)
      end

      # When he confirmed it says little; the trade itself does, once it is uploaded.
      def bought_on(purchase)
        day = LocalDay.of(purchase.created_at).beginning_of_day
        purchase.portfolio.trades.kept.buys.where(asset_id: purchase.asset_id, executed_at: day..).minimum(:executed_at)&.to_date
      end

      def give_back(decision, exits)
        taken = exits.pluck(:side)
        decision.released_exits.reject { |exit_price| taken.include?(exit_price["side"]) }.each { |exit_price| exits.create!(exit_price) }
        decision.update!(settled_at: nil, released_exits: [])
      end
    end
  end
end
