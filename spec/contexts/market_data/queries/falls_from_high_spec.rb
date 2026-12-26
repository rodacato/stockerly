require "rails_helper"

RSpec.describe MarketData::Queries::FallsFromHigh do
  def closes(asset, count)
    rows = Array.new(count) { |n| { asset_id: asset.id, date: (n + 1).days.ago.to_date, interval: "1d", close: n == 30 ? 200 : 150, source: "test", fetched_at: Time.current } }
    AssetPriceHistory.insert_all!(rows)
  end

  it "compares each price with its high of the year, once there is enough history" do
    known = create(:asset, current_price: 160)
    young = create(:asset, current_price: 160)
    closes(known, 60)
    closes(young, 59)

    falls = described_class.call([ known, young ])

    expect(falls.keys).to eq([ known.id ])
    expect(falls[known.id]).to have_attributes(percent: 20, band: :deep)
  end

  it "reads closes stored before a split in today's shares, and leaves the adjusted ones" do
    asset = create(:asset, current_price: 16)
    closes(asset, 60)
    ex_date = 5.days.ago.to_date
    StockSplit.create!(asset: asset, ex_date: ex_date, ratio_from: 1, ratio_to: 10)
    asset.asset_price_histories.where(date: ...ex_date).update_all(fetched_at: 6.days.ago)
    asset.asset_price_histories.where(date: ex_date..).update_all(close: 15)

    expect(described_class.call([ asset ])[asset.id].percent).to eq(20)
    expect(MarketData::Queries::WorstFall.call(asset)).to eq(25)
  end
end
