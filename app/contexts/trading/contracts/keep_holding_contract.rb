module Trading
  module Contracts
    class KeepHoldingContract < ApplicationContract
      params do
        required(:current_price).filled(:decimal)
        required(:reason).filled(:string, max_size?: 500)
        optional(:exit_price).maybe(:string)
        optional(:exit_note).maybe(:string, max_size?: 500)
      end

      rule(:exit_price) do
        next if value.blank?

        price = Domain::TypedPrice.parse(value)
        if price.nil? || !price.positive?
          key.failure(:not_a_price)
        elsif price == values[:current_price]
          key.failure(:same_as_today)
        end
      end
    end
  end
end
