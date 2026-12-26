module Trading
  module Contracts
    class PlanSaleContract < ApplicationContract
      params do
        required(:reason).filled(:string, max_size?: 500)
        required(:part).filled(:string, included_in?: Decision::PARTS.keys)
      end
    end
  end
end
