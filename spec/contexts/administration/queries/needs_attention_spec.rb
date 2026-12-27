require "rails_helper"

RSpec.describe Administration::Queries::NeedsAttention do
  let(:user) { create(:user, created_at: 1.month.ago) }

  def found = described_class.call(user: user).map { |item| [ item.kind, item.subject ] }

  def without_stale = found.reject { |kind, _| kind == :stale }

  before { register_queue_worker }

  it "finds nothing when the queue is attended and the data arrives" do
    allow(DataFreshness).to receive(:stale_for_owner).and_return({})

    expect(found).to be_empty
  end

  it "puts a dead queue first and does not also blame the data it stopped" do
    SolidQueue::Process.delete_all
    create(:asset, :crypto, price_updated_at: 2.days.ago)

    expect(found).to eq([ [ :queue, nil ] ])
  end

  it "says it is paused instead of calling the silence a failure" do
    SiteConfig.set(PausableSync::KEY, false)
    create(:asset, :crypto, price_updated_at: 2.days.ago)

    expect(found).to eq([ [ :paused, nil ] ])
  end

  it "names a source that failed, and not one nobody has asked yet" do
    create(:integration, provider_name: "Finnhub", connection_status: :disconnected, last_failure_tag: "unauthorized", last_failure_at: 1.hour.ago)
    create(:integration, provider_name: "Alpaca", connection_status: :disconnected)

    expect(without_stale).to eq([ [ :source, "Finnhub" ] ])
  end

  it "asks for a key only when an asset depends on it" do
    create(:integration, :keyless, provider_name: "CoinGecko", requires_api_key: true)
    create(:integration, :keyless, provider_name: "Banxico", requires_api_key: true)
    expect(without_stale).to be_empty

    create(:asset, :crypto, currency: "USD")
    expect(without_stale).to eq([ [ :key, "CoinGecko" ], [ :key, "Banxico" ] ])
  end

  it "asks no key for the benchmark it follows for him, unless he holds it" do
    create(:integration, :keyless, provider_name: "Banxico", requires_api_key: true)
    create(:asset, :etf, symbol: "SPY", currency: "USD")
    expect(without_stale).to be_empty

    expect(described_class.call(user: user, held: [ "SPY" ]).map(&:subject)).to include("Banxico")
  end

  it "asks no provider anything" do
    create(:integration, provider_name: "DataBursatil", api_key_encrypted: "token")
    asked = stub_request(:any, /./)
    found

    expect(asked).not_to have_been_made
  end

  it "names what stopped arriving, once the instance is older than the wait" do
    create(:asset, :crypto, price_updated_at: 2.days.ago)
    expect(found).to include([ :stale, :prices_crypto ])

    user.update!(created_at: 1.hour.ago)
    User.where.not(id: user.id).update_all(created_at: 1.hour.ago)
    expect(found).to be_empty
  end

  it "says the assistant's model does not answer" do
    create(:integration, provider_name: "Asistente", provider_type: "Assistant", connection_status: :disconnected, last_failure_tag: "unreachable")

    expect(without_stale).to eq([ [ :assistant, nil ] ])
  end

  it "warns when two-step login has no recovery code left" do
    enrolled = create(:user, :with_totp, created_at: 1.month.ago)
    enrolled.otp_recovery_codes.update_all(consumed_at: Time.current)

    expect(described_class.call(user: enrolled).map(&:kind)).to include(:recovery_codes)
  end

  it "counts the jobs that failed" do
    job = SolidQueue::Job.create!(queue_name: "default", class_name: "SyncFxHistoryJob", arguments: [])
    SolidQueue::FailedExecution.create!(job: job, error: "boom")

    expect(found).to include([ :failed_jobs, 1 ])
  end
end
