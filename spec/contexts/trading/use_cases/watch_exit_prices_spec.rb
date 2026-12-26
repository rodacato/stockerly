require "rails_helper"

RSpec.describe Trading::UseCases::WatchExitPrices do
  let(:portfolio) { create(:portfolio) }
  let(:asset) { create(:asset, symbol: "NVDA", current_price: 150) }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset) }
  let!(:exit_price) { create(:exit_price, portfolio: portfolio, asset: asset, price: 135) }

  def price(amount) = described_class.call(asset_id: asset.id, price: amount.to_s)

  it "records the first crossing, tells the owner once and keeps it pending after a recovery" do
    [ 140, 134.5, 120, 150 ].each { |amount| price(amount) }

    expect(exit_price.reload).to have_attributes(crossed_price: 134.5, crossed_at: be_present)
    expect(portfolio.user.notifications.sole).to have_attributes(
      title: "NVDA llegó a tu precio de salida", body: "Pusiste 135 USD. Está en 134.5.",
      notification_type: "alert_triggered", path: "/market/NVDA"
    )
  end

  it "counts the exact price as reached, on either side" do
    above = create(:exit_price, portfolio: portfolio, asset: asset, side: "above", price: 200)

    expect(price(200)).to eq([ above ])
    expect(price(135)).to eq([ exit_price ])
  end

  it "records one crossing when two syncs see it at once" do
    stale_copy = ExitPrice.find(exit_price.id)

    expect(exit_price.cross!(130.to_d)).to be(true)
    expect(stale_copy.cross!(129.to_d)).to be(false)
    expect(exit_price.reload.crossed_price).to eq(130)
  end

  it "does not cross an exit moved while the sync was running" do
    seen_by_the_sync = ExitPrice.find(exit_price.id)
    exit_price.move_to!(100)

    expect(seen_by_the_sync.cross!(130.to_d)).to be(false)
    expect(exit_price.reload.crossed_at).to be_nil
  end

  it "says nothing over an old quote, a missing price or something no longer held" do
    expect(price(0)).to be_empty

    asset.update!(price_updated_at: 5.days.ago)
    expect(price(100)).to be_empty

    asset.update!(price_updated_at: Time.current)
    position.update!(status: :closed)
    expect(price(100)).to be_empty
    expect(position.ended_exits.sole).to include("crossed_at" => nil)
  end

  it "waits again once the owner moves the exit" do
    price(130)
    asset.update!(current_price: 130)
    Trading::UseCases::KeepHolding.call(portfolio: portfolio, asset: asset, params: { reason: "Aguanto", exit_price: "100" })
    price(125)

    expect(exit_price.reload).to have_attributes(price: 100, crossed_at: nil)
  end

  it "runs on every price the market sends" do
    expect(Trading::Handlers::WatchExitPricesOnPriceUpdate.async?).to be(true)

    Trading::Handlers::WatchExitPricesOnPriceUpdate.call({ asset_id: asset.id, new_price: "130" })

    expect(exit_price.reload.crossed_at).to be_present
  end
end
