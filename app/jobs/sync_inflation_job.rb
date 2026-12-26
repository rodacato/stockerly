class SyncInflationJob < ApplicationJob
  include PausableSync
  include SyncLogging

  TASK = "Inflation Sync".freeze

  queue_as :default

  def perform
    case MarketData::UseCases::SyncInflation.call
    in Dry::Monads::Success(stored:) then log_sync_success(TASK, message: "#{stored} months stored")
    in Dry::Monads::Failure[ _, message ] then log_sync_failure(TASK, message)
    end
  end
end
