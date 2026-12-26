module MarketData
  module Events
    # A company has reports whose risks nobody has summarised yet.
    class ReportsFiled < BaseEvent
      attribute :asset_id, Types::Integer
    end
  end
end
