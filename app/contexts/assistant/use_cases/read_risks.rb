module Assistant
  module UseCases
    # Reads a company's reports and says what can go wrong, only over sentences that are in them.
    # Which companies he holds is his to share, so it asks for the same switch.
    class ReadRisks < ApplicationUseCase
      MAX_TOKENS = 2_500

      def call(asset_id:)
        connection = Administration::Queries::AssistantConnection.call
        return Failure([ :not_connected, nil ]) unless connection&.dig(:status) == :connected && connection[:read_holdings]

        company = MarketData::Queries::ReportTexts.call(asset_id: asset_id)
        return Failure([ :no_reports, nil ]) if company.nil? || company[:reports].empty?

        publish(Events::RisksRead.new(asset_id: asset_id, risks: Domain::RiskReading.risks(ask(connection, company), company[:reports].pluck(:text))))
      rescue Gateways::AnthropicMessages::Refused => e
        Failure([ :provider_error, e.message ])
      rescue Gateways::AnthropicMessages::Error => e
        # It may have been charged already, so it counts as one of the tries.
        publish(Events::RisksRead.new(asset_id: asset_id, risks: []))
        Failure([ :provider_error, e.message ])
      end

      private

      def ask(connection, company)
        gateway = Gateways::AnthropicMessages.new(base_url: connection[:base_url], api_key: connection[:api_key].to_s, model: connection[:model], timeout: 180)
        reply = +""
        gateway.stream(system: Domain::RiskReading::INSTRUCTIONS, messages: [ { role: "user", content: Domain::RiskReading.question(company) } ], max_tokens: MAX_TOKENS) { |text| reply << text }
        reply
      end
    end
  end
end
