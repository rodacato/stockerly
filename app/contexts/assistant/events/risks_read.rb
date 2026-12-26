module Assistant
  module Events
    # What the model found in a company's reports, already held against their text.
    class RisksRead < BaseEvent
      attribute :asset_id, Types::Integer
      attribute :risks, Types::Array.of(Types::Hash)
    end
  end
end
