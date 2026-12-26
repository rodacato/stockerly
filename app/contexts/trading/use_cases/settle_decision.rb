module Trading
  module UseCases
    # The owner says he did it at the broker, or takes it back. Selling all
    # of it ends both exits; selling part ends only the one that was reached.
    class SettleDecision < SimpleUseCase
      def call(portfolio:, decision_id:, done: true)
        decision = portfolio.decisions.where(kind: %i[sell buy]).find(decision_id)

        decision.with_lock do
          next if decision.settled_at.present? == done

          done ? settle(portfolio, decision) : undo(portfolio, decision)
        end
        decision
      end

      private

      def settle(portfolio, decision)
        return decision.update!(settled_at: Time.current) if decision.buy?

        exits = portfolio.exit_prices.where(asset_id: decision.asset_id)
        exits = exits.crossed unless decision.part == "all"
        released = exits.map { |exit_price| exit_price.slice(*ExitPrice::MEMORY) }
        exits.destroy_all
        decision.update!(settled_at: Time.current, released_exits: released)
      end

      def undo(portfolio, decision)
        taken = portfolio.exit_prices.where(asset_id: decision.asset_id).pluck(:side)
        decision.released_exits.reject { |exit_price| taken.include?(exit_price["side"]) }
                .each { |exit_price| portfolio.exit_prices.create!(asset_id: decision.asset_id, **exit_price.symbolize_keys) }
        decision.update!(settled_at: nil, released_exits: [])
      end
    end
  end
end
