module Trading
  module UseCases
    class DropPurchase < SimpleUseCase
      def call(portfolio:, decision_id:)
        purchase = portfolio.decisions.buy.where(settled_at: nil).find(decision_id)

        portfolio.decisions.create!(asset: purchase.asset, kind: :buy_dropped, replaces: purchase, price: purchase.asset.current_price)
      end
    end
  end
end
