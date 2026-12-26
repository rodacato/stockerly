module Trading
  module UseCases
    # Writes down a sale the owner means to make at the broker.
    class PlanSale < ApplicationUseCase
      def call(portfolio:, asset:, params:)
        refusal = Domain::DecisionGate.refusal(portfolio: portfolio, asset: asset)
        return Failure([ refusal, asset.symbol ]) if refusal

        attrs = yield validate(Contracts::PlanSaleContract, params.to_h.transform_values { |text| text.to_s.strip })

        Success(portfolio.decisions.create!(asset: asset, kind: :sell, reason: attrs[:reason], part: attrs[:part], price: asset.current_price))
      end
    end
  end
end
