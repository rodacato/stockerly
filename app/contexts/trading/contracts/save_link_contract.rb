module Trading
  module Contracts
    class SaveLinkContract < ApplicationContract
      params do
        required(:url).filled(:string, max_size?: SavedLink::LONGEST[:url])
        optional(:title).maybe(:string, max_size?: SavedLink::LONGEST[:title])
        optional(:quote).maybe(:string, max_size?: SavedLink::LONGEST[:quote])
        required(:symbol).filled(:string)
      end

      rule(:url) { key.failure(:not_web) unless SavedLink.web?(value) }
    end
  end
end
