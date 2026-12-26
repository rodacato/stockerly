module Trading
  module UseCases
    class RemoveExitPrice < SimpleUseCase
      def call(portfolio:, exit_price_id:)
        exit_price = portfolio.exit_prices.find(exit_price_id)

        portfolio.transaction do
          exit_price.destroy!
          portfolio.decisions.create!(asset: exit_price.asset, kind: :exit_removed, exit_side: exit_price.side,
                                      exit_price: exit_price.price, price: exit_price.asset.current_price)
        end
      end
    end
  end
end
