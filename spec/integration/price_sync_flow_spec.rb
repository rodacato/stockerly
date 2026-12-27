require "rails_helper"

RSpec.describe "Price Sync Flow (E2E)", type: :model do
  include ActiveJob::TestHelper

  let(:user)  { create(:user) }
  let(:asset) { create(:asset, symbol: "AAPL", asset_type: :stock, sync_status: :active, current_price: 150.00, price_updated_at: 10.minutes.ago) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  before do
    create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: 100)
    create(:exit_price, portfolio: portfolio, asset: asset, side: "above", price: 180)
    create(:integration, provider_name: "Finnhub", api_key_encrypted: "test_key")
    stub_finnhub_quote("AAPL", current: 189.43)
  end

  it "syncs price → watches the exit prices → creates notification" do
    # Wire up event subscriptions for this test
    EventBus.subscribe(MarketData::Events::AssetPriceUpdated, Trading::Handlers::WatchExitPricesOnPriceUpdate)

    # Execute the sync job and all async handlers inline
    perform_enqueued_jobs do
      SyncSingleAssetJob.perform_now(asset.id)
    end

    # 1. Asset price was updated
    asset.reload
    expect(asset.current_price.to_f).to eq(189.43)
    expect(asset.price_updated_at).to be_present

    # 2. The exit price was crossed
    expect(ExitPrice.sole.crossed_at).to be_present

    # 3. Notification was created
    expect(Notification.count).to eq(1)
    notification = Notification.last
    expect(notification.user).to eq(user)
    expect(notification.title).to include("AAPL")
    expect(notification.notification_type).to eq("alert_triggered")

    # 4. SystemLog was created
    expect(SystemLog.where(task_name: "Price Sync: AAPL").count).to eq(1)
  end
end
