require "rails_helper"

RSpec.describe Trading::UseCases::ImportTrades, "with trades from before a split" do
  let(:user) { create(:user, preferred_currency: "USD") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "NVDA", currency: "USD", current_price: 100) }
  let(:split_on) { 1.week.ago.to_date }

  before do
    [ 30, 20, 2 ].each { |days| FxRateHistory.record(base: "USD", quote: "MXN", date: days.days.ago.to_date, rate: 18) }
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: split_on, ratio_from: 1, ratio_to: 10)
  end

  def import(*rows)
    rows = rows.map { |side, shares, price, days, splits| { asset_symbol: "NVDA", side: side, shares: shares, price_per_share: price, currency: "USD", executed_at: days.days.ago.to_date.iso8601, splits_applied: splits } }
    described_class.call(user: user.reload, rows: rows, dry_run: false)
  end

  it "states them in today's shares, also those of a later file" do
    import([ "buy", "10", "1000", 30 ])
    import([ "buy", "10", "900", 20 ])

    expect(portfolio.positions.sole).to have_attributes(shares: 200, avg_cost: 95)
  end

  it "keeps open what a sale after the split leaves, and does not take it for overselling" do
    import([ "buy", "10", "1000", 30 ], [ "sell", "50", "100", 2 ])

    expect(portfolio.positions.sole).to have_attributes(shares: 50, status: "open")
  end

  it "leaves alone a row that already carries the split" do
    import([ "buy", "100", "100", 30, "#{split_on.iso8601} 1:10" ])

    expect(portfolio.positions.sole.shares).to eq(100)
  end

  it "gives a row that carries an earlier split only the one that came later" do
    earlier = 25.days.ago.to_date
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: earlier, ratio_from: 1, ratio_to: 2)
    import([ "buy", "20", "500", 30, "#{earlier.iso8601} 1:2" ], [ "buy", "10", "900", 20 ])

    expect(portfolio.positions.sole.shares).to eq(300)
  end
end
