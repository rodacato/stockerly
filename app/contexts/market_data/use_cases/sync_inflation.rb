module MarketData
  module UseCases
    # Keeps the last year of yearly inflation. Banxico publishes one figure a month and may
    # correct it, so the range is asked again each time.
    class SyncInflation < ApplicationUseCase
      LOOKBACK = 1.year

      def call(to: Date.current, gateway: nil)
        gateway ||= Gateways::BanxicoGateway.new
        readings = yield GatewayChain.breaker_for("banxico").call { gateway.fetch_annual_inflation(from: to - LOOKBACK, to: to) }

        readings.each { |reading| InflationReading.find_or_initialize_by(month: reading[:month]).update!(annual_rate: reading[:rate]) }
        Success(stored: readings.size)
      rescue Gateways::ApiKeyNotConfiguredError => e
        Failure([ :not_configured, e.message ])
      end
    end
  end
end
