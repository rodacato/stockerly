require "rails_helper"

RSpec.describe RecheckFailedSourcesJob do
  it "asks again only the data sources that failed" do
    failed = create(:integration, provider_name: "Finnhub", connection_status: :disconnected, last_failure_at: 1.day.ago)
    create(:integration, provider_name: "Alpaca", connection_status: :disconnected)
    create(:integration, provider_name: "Asistente", provider_type: "Assistant", connection_status: :disconnected, last_failure_at: 1.day.ago)

    expect { described_class.perform_now }.to have_enqueued_job(SyncIntegrationJob).once.with(failed.id)
  end
end
