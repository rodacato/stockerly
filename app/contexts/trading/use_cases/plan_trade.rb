module Trading
  module UseCases
    # Writes down a sale or a purchase the owner means to make at the broker.
    class PlanTrade < ApplicationUseCase
      CONTRACTS = { "sell" => Contracts::PlanSaleContract, "buy" => Contracts::PlanPurchaseContract }.freeze

      def call(portfolio:, asset:, kind:, params:)
        refusal = Domain::DecisionGate.refusal(portfolio: portfolio, asset: asset)
        return Failure([ refusal, asset.symbol ]) if refusal

        attrs = yield validate(CONTRACTS.fetch(kind), params.to_h.transform_values { |text| text.to_s.strip })

        Success(portfolio.decisions.create!(asset: asset, kind: kind, reason: attrs[:reason], part: attrs[:part],
                                            amount: Domain::TypedPrice.parse(attrs[:amount]), price: asset.current_price))
      end
    end
  end
end
