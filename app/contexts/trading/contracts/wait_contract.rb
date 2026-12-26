module Trading
  module Contracts
    class WaitContract < ApplicationContract
      params do
        required(:reason).filled(:string, max_size?: 500)
        required(:days).filled(:string, included_in?: Decision::WAITS)
      end
    end
  end
end
