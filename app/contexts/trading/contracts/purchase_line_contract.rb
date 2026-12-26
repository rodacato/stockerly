module Trading
  module Contracts
    class PurchaseLineContract < ApplicationContract
      params do
        required(:current_price).filled(:decimal)
        required(:amount).filled(:string)
        optional(:exit_price).maybe(:string)
      end

      rule(:amount) do
        key.failure(:not_a_price) unless Domain::TypedPrice.parse(value, scale: 2)&.positive?
      end

      rule(:exit_price) do
        next if value.blank?

        price = Domain::TypedPrice.parse(value)
        key.failure(:not_a_price) unless price&.positive?
        key.failure(:same_as_today) if price == values[:current_price]
      end
    end
  end
end
