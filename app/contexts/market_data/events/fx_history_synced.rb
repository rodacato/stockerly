module MarketData
  module Events
    class FxHistorySynced < BaseEvent
      attribute :count, Types::Integer
    end
  end
end
