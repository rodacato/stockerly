require "rails_helper"

RSpec.describe Trading::Handlers::ApplyKnownSplits do
  let(:user) { create(:user, preferred_currency: "USD") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "NVDA", currency: "USD", current_price: 100) }

  before do
    [ 1.month.ago, 30.days.ago, 20.days.ago, 2.days.ago ].each { |day| FxRateHistory.record(base: "USD", quote: "MXN", date: day.to_date, rate: 18) }
    create(:stock_split, asset: asset, ex_date: 1.week.ago.to_date, ratio_from: 1, ratio_to: 10)
    [ Trading::Events::TradeExecuted, Trading::Events::TradesImported ].each { |event| EventBus.subscribe(event, described_class) }
  end

  it "states a purchase from before the split in today's shares as soon as it is typed, once" do
    saved = Array.new(2) { |time| Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "NVDA", side: "buy", shares: 10, price_per_share: 1_000 + time, executed_at: 1.month.ago.to_date.iso8601 }).value!.shares }

    expect(saved).to eq([ 100, 100 ])
    expect(portfolio.trades.pluck(:shares)).to eq([ 100, 100 ])
    expect(portfolio.positions.sole.shares).to eq(200)
  end

  it "does the same with a file" do
    row = { asset_symbol: "NVDA", side: "buy", shares: "10", price_per_share: "1000", currency: "USD", executed_at: 1.month.ago.to_date.iso8601 }
    Trading::UseCases::ImportTrades.call(user: user, rows: [ row ], dry_run: false)
    expect(portfolio.positions.sole.shares).to eq(100)
  end

  describe "with files that state each trade in the shares of its day" do
    def import(*rows)
      rows = rows.map { |side, shares, price, on| { asset_symbol: "NVDA", side: side, shares: shares, price_per_share: price, currency: "USD", executed_at: on.to_date.iso8601 } }
      Trading::UseCases::ImportTrades.call(user: user.reload, rows: rows, dry_run: false)
    end

    it "states a later file in today's shares too" do
      import([ "buy", "10", "1000", 30.days.ago ])
      import([ "buy", "10", "900", 20.days.ago ])

      expect(portfolio.positions.sole).to have_attributes(shares: 200, avg_cost: 95)
    end

    it "keeps open what a sale after the split leaves, and does not take it for overselling" do
      import([ "buy", "10", "1000", 30.days.ago ], [ "sell", "50", "100", 2.days.ago ])

      expect(portfolio.positions.sole).to have_attributes(shares: 50, status: "open")
    end
  end

  it "does not split again a file that already carries it" do
    row = { asset_symbol: "NVDA", side: "buy", shares: "100", price_per_share: "100", currency: "USD", executed_at: 1.month.ago.to_date.iso8601, splits_applied: "#{1.week.ago.to_date.iso8601} 1:10" }
    Trading::UseCases::ImportTrades.call(user: user, rows: [ row ], dry_run: false)
    expect(portfolio.positions.sole.shares).to eq(100)
  end
end
