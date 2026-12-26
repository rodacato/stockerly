module Trading
  module Contracts
    class PlanPurchaseContract < ApplicationContract
      params do
        required(:reason).filled(:string, max_size?: 500)
        required(:amount).filled(:string)
      end

      rule(:amount) do
        amount = Domain::TypedPrice.parse(value)
        key.failure(:not_a_price) unless amount&.positive?
      end
    end
  end
end
