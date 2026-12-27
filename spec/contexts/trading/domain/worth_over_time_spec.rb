require "rails_helper"

RSpec.describe Trading::Domain::WorthOverTime do
  include ActiveSupport::Testing::TimeHelpers

  let(:portfolio) { create(:portfolio, user: create(:user, preferred_currency: "MXN")) }
  let(:asset) { create(:asset, currency: "MXN", current_price: 100) }

  def buy(shares, days_ago)
    create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: shares, price_per_share: 100, currency: "MXN", fx_rate_at_execution: 1, executed_at: days_ago.days.ago)
  end

  def value(days_ago, worth)
    create(:portfolio_snapshot, portfolio: portfolio, date: days_ago.days.ago.to_date, currency: "MXN", total_value: worth)
  end

  def points = described_class.call(portfolio: portfolio, currency: "MXN").map { |point| [ point.value, point.contributed ] }

  it "counts what was put in on a day nobody valued" do
    buy(10, 5)
    buy(5, 3)
    value(4, 1_000)
    value(2, 1_500)

    expect(points).to eq([ [ 1_000, 1_000 ], [ 1_500, 1_500 ] ])
  end

  it "leaves out the days valued before a correction, until they are valued again" do
    trade = buy(10, 3)
    value(5, 500)
    value(4, 500)
    stale = value(2, 1_500)
    travel_to(1.minute.from_now) { trade.update!(shares: 15) }
    expect(points).to eq([ [ 500, 500 ], [ 500, 500 ] ])

    stale.update!(total_value: 2_000, updated_at: 2.minutes.from_now)
    expect(points.last).to eq([ 2_000, 2_000 ])
  end

  it "keeps the days valued before a split, which changes no worth" do
    travel_to(1.hour.ago) do
      buy(10, 5)
      value(4, 1_000)
      value(2, 1_000)
    end
    Trading::Domain::SplitAdjuster.new(asset_id: asset.id, ex_date: Date.current, ratio_from: 1, ratio_to: 2).adjust!

    expect(points).to eq([ [ 1_000, 1_000 ], [ 1_000, 1_000 ] ])
  end
end
