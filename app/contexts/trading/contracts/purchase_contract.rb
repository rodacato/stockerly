module Trading
  module Contracts
    class PurchaseContract < ApplicationContract
      params do
        required(:reason).filled(:string, max_size?: 500)
        optional(:exit_note).maybe(:string, max_size?: 500)
      end
    end
  end
end
