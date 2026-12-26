module Assistant
  module Handlers
    class ReadRisks
      def self.async? = true

      def self.call(event)
        asset_id = event.is_a?(Hash) ? event[:asset_id] : event.asset_id
        UseCases::ReadRisks.call(asset_id: asset_id)
      end
    end
  end
end
