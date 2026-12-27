module Administration
  module UseCases
    module Onboarding
      # What Hoy and Compras read besides what he holds. Each asset asks for its own price when it is
      # added, at any hour; the scheduled syncs wait for the market to open.
      class LaunchInitialSync < SimpleUseCase
        BENCHMARK = "SPY".freeze

        def call(user:)
          Assets::TrackMissingSymbols.call(symbols: [ BENCHMARK ], user: user)
          RefreshFxRatesJob.perform_later
          SyncMarketIndicesJob.perform_later
        end
      end
    end
  end
end
