require "rails_helper"

RSpec.describe SyncSplitsJob, type: :job do
  let(:gateway) { instance_double(MarketData::Gateways::AlpacaGateway) }
  let(:asset) { create(:asset, :stock) }
  let(:portfolio) { create(:portfolio) }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset, status: :open) }

  before do
    create(:integration, provider_name: "Alpaca", api_key_encrypted: "PKID:secret")
    allow(MarketData::Gateways::AlpacaGateway).to receive(:new).and_return(gateway)
  end

  it "creates stock splits from the corporate-actions feed" do
    split_data = [
      { date: Date.new(2026, 2, 15), numerator: 4, denominator: 1 }
    ]
    allow(gateway).to receive(:fetch_splits).with(asset.symbol)
      .and_return(Dry::Monads::Success(split_data))

    expect { described_class.perform_now }.to change(StockSplit, :count).by(1)
  end

  it "publishes Trading::Events::SplitDetected for new splits" do
    split_data = [
      { date: Date.new(2026, 2, 20), numerator: 2, denominator: 1 }
    ]
    allow(gateway).to receive(:fetch_splits)
      .and_return(Dry::Monads::Success(split_data))

    handler = class_double(Trading::Handlers::AdjustPositionsOnSplit, call: nil)
    EventBus.subscribe(Trading::Events::SplitDetected, handler)

    described_class.perform_now

    expect(handler).to have_received(:call).with(
      have_attributes(asset_id: asset.id, ex_date: Date.new(2026, 2, 20), ratio_from: 1, ratio_to: 2)
    )
  end

  it "skips already-known splits" do
    create(:stock_split, asset: asset, ex_date: Date.new(2026, 1, 10), ratio_from: 1, ratio_to: 3)
    split_data = [
      { date: Date.new(2026, 1, 10), numerator: 3, denominator: 1 }
    ]
    allow(gateway).to receive(:fetch_splits)
      .and_return(Dry::Monads::Success(split_data))

    expect { described_class.perform_now }.not_to change(StockSplit, :count)
  end
  # The whole run used to report success even when every gateway in the chain
  # had failed, which is the one thing Registros must never say.
  describe "when the provider cannot be reached" do
    before do
      allow(gateway).to receive(:fetch_splits)
        .and_return(Dry::Monads::Failure([ :gateway_error, "Alpaca 503" ]))
    end

    it "logs a failure naming the assets it could not check" do
      described_class.perform_now

      log = SystemLog.where(task_name: "Splits Sync").last
      expect(log).to be_error
      expect(log.error_message).to include(asset.symbol)
    end

    it "does not report success" do
      described_class.perform_now

      expect(SystemLog.where(task_name: "Splits Sync", severity: :success)).to be_empty
    end
  end

  it "asks for what was sold lately too, because its dividends are still settled" do
    position.update!(status: :closed, shares: 0, closed_at: 20.days.ago)
    allow(gateway).to receive(:fetch_splits).and_return(Dry::Monads::Success([ { date: Date.new(2026, 2, 15), numerator: 4, denominator: 1 } ]))

    expect { described_class.perform_now }.to change(StockSplit, :count).by(1)
  end
end
