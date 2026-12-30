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

  it "restates the last price when it is from before the split, and only then" do
    allow(gateway).to receive(:fetch_splits).and_return(Dry::Monads::Success([ { date: Date.current, numerator: 10, denominator: 1 } ]))
    asset.update!(current_price: 1_000, price_updated_at: 1.day.ago)
    fresh = create(:position, portfolio: portfolio, asset: create(:asset, :stock, current_price: 100, price_updated_at: Time.current)).asset

    described_class.perform_now

    expect(asset.reload.current_price).to eq(100)
    expect(fresh.reload.current_price).to eq(100)
  end

  it "leaves alone a price that arrived while it was asking" do
    asset.update!(current_price: 1_000, price_updated_at: 1.day.ago)
    allow(gateway).to receive(:fetch_splits) do
      Asset.where(id: asset.id).update_all(current_price: 95, price_updated_at: Time.current)
      Dry::Monads::Success([ { date: Date.current, numerator: 10, denominator: 1 } ])
    end

    described_class.perform_now

    expect(asset.reload.current_price).to eq(95)
  end

  it "announces the split even when the asset itself is no longer valid" do
    asset.update_columns(current_price: 1_000, price_updated_at: 1.day.ago, name: "")
    allow(gateway).to receive(:fetch_splits).and_return(Dry::Monads::Success([ { date: Date.current, numerator: 10, denominator: 1 } ]))
    handler = class_double(Trading::Handlers::AdjustPositionsOnSplit, call: nil)
    EventBus.subscribe(Trading::Events::SplitDetected, handler)

    described_class.perform_now

    expect(handler).to have_received(:call)
    expect(asset.reload.current_price).to eq(100)
  end

  describe "for an asset he follows without holding it" do
    let!(:followed) { create(:asset, :stock, current_price: 1_000, price_updated_at: 1.day.ago) }
    let(:handler) { class_double(Trading::Handlers::AdjustPositionsOnSplit, call: nil) }

    before do
      position.destroy!
      create(:watchlist_item, user: portfolio.user, asset: followed)
      allow(gateway).to receive(:fetch_splits).and_return(Dry::Monads::Success([ { date: Date.current, numerator: 10, denominator: 1 } ]))
      EventBus.subscribe(Trading::Events::SplitDetected, handler)
    end

    it "reads its closes in today's shares, so the split is no fall" do
      create(:asset_price_history, asset: followed, date: Date.yesterday, close: 1_000, fetched_at: 1.day.ago)
      described_class.perform_now

      expect(MarketData::Queries::PriceSeries.recent_closes([ followed ])[followed.id]).to eq([ 100 ])
      expect(followed.reload.current_price).to eq(100)
      expect(handler).not_to have_received(:call)
    end

    it "restates once the price he began to follow it at, unless he began after the split" do
      before = WatchlistItem.sole.tap { |item| item.update!(entry_price: 1_000, created_at: 1.month.ago) }
      after = create(:watchlist_item, asset: followed, entry_price: 100)
      followed.update!(current_price: 100, price_updated_at: Time.current)
      2.times { described_class.perform_now }

      expect([ before, after ].map { |item| item.reload.entry_price }).to eq([ 100, 100 ])
    end

    it "restates it too when he began that night, with the price still in the old shares" do
      WatchlistItem.sole.update!(entry_price: 1_000, created_at: Date.current.beginning_of_day + 1.minute)
      described_class.perform_now

      expect(WatchlistItem.sole.entry_price).to eq(100)
    end

    it "announces it once he holds the asset, until it is applied" do
      described_class.perform_now
      create(:position, portfolio: portfolio, asset: followed, status: :open)
      described_class.perform_now
      expect(handler).to have_received(:call).with(have_attributes(asset_id: followed.id, ratio_to: 10)).once

      SplitAdjustment.create!(asset: followed, ex_date: Date.current, ratio_from: 1, ratio_to: 10)
      described_class.perform_now
      expect(handler).to have_received(:call).once
    end

    it "announces it for what he sold long ago, whose old closes it restates" do
      create(:position, portfolio: portfolio, asset: followed, status: :closed, shares: 0, closed_at: 1.year.ago)
      described_class.perform_now

      expect(handler).to have_received(:call).with(have_attributes(asset_id: followed.id))
    end

    it "asks for none of a paused asset, nor of crypto" do
      followed.disabled!
      create(:watchlist_item, user: portfolio.user, asset: create(:asset, :crypto))
      described_class.perform_now

      expect(gateway).not_to have_received(:fetch_splits)
    end
  end
end
