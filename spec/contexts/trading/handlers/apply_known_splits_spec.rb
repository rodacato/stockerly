require "rails_helper"

RSpec.describe Trading::Handlers::ApplyKnownSplits do
  include ActiveJob::TestHelper

  let(:user) { create(:user, preferred_currency: "USD") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "NVDA", currency: "USD", current_price: 100) }

  before do
    FxRateHistory.record(base: "USD", quote: "MXN", date: 1.month.ago.to_date, rate: 18)
    create(:stock_split, asset: asset, ex_date: 1.week.ago.to_date, ratio_from: 1, ratio_to: 10)
    [ Trading::Events::TradeExecuted, Trading::Events::TradesImported ].each { |event| EventBus.subscribe(event, described_class) }
  end

  it "states a purchase from before the split in today's shares as soon as it is typed, once" do
    perform_enqueued_jobs do
      2.times { |time| Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "NVDA", side: "buy", shares: 10, price_per_share: 1_000 + time, executed_at: 1.month.ago.to_date.iso8601 }) }
    end

    expect(portfolio.trades.pluck(:shares)).to eq([ 100, 100 ])
    expect(portfolio.positions.sole.shares).to eq(200)
  end

  it "does the same with a file" do
    row = { asset_symbol: "NVDA", side: "buy", shares: "10", price_per_share: "1000", currency: "USD", executed_at: 1.month.ago.to_date.iso8601 }
    perform_enqueued_jobs { Trading::UseCases::ImportTrades.call(user: user, rows: [ row ], dry_run: false) }
    expect(portfolio.positions.sole.shares).to eq(100)
  end

  it "does not split again a file that already carries it" do
    row = { asset_symbol: "NVDA", side: "buy", shares: "100", price_per_share: "100", currency: "USD", executed_at: 1.month.ago.to_date.iso8601, splits_applied: "#{1.week.ago.to_date.iso8601} 1:10" }
    perform_enqueued_jobs { Trading::UseCases::ImportTrades.call(user: user, rows: [ row ], dry_run: false) }
    expect(portfolio.positions.sole.shares).to eq(100)
  end
end
