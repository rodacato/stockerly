require "rails_helper"

RSpec.describe "Exit prices outlive the trades around them" do
  let(:user) { create(:user, preferred_currency: "USD") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let!(:asset) { create(:asset, symbol: "NVDA", current_price: 150) }

  def trade(side, shares)
    result = Trading::UseCases::ExecuteTrade.call(user: user, params: {
      asset_symbol: asset.symbol, side: side, shares: shares, price_per_share: 150.0, fx_rate_at_execution: 18
    })
    expect(result).to be_success
  end

  it "keeps both after buying more, selling part, writing a new reason and resetting the trades" do
    portfolio
    trade("buy", 10.0)
    keep = ->(params) { Trading::UseCases::KeepHolding.call(portfolio: portfolio, asset: asset, params: { reason: "x" }.merge(params)) }
    keep.(exit_price: "120")
    keep.(exit_price: "200")

    trade("buy", 5.0)
    trade("sell", 4.0)
    keep.({})
    Trading::UseCases::ResetPortfolioData.call(portfolio: portfolio)

    expect(portfolio.exit_prices.order(:price).pluck(:price)).to eq([ 120, 200 ])
  end

  it "ends them, and what was answered, when all of it is sold" do
    portfolio
    trade("buy", 10.0)
    Trading::UseCases::KeepHolding.call(portfolio: portfolio, asset: asset, params: { reason: "Sus chips", exit_price: "120" })
    Trading::UseCases::PlanSale.call(portfolio: portfolio, asset: asset, params: { reason: "Pesa mucho", part: "all" })
    trade("sell", 10.0)
    expect(portfolio.reload.exit_prices).to be_empty

    trade("buy", 3.0)
    expect(Trading::UseCases::LoadToday.call(user: user)).to include(state: :calm, sales: [])
    expect(Trading::UseCases::LoadAssetDecision.call(user: user, asset: asset)[:holding]).to have_attributes(last: nil, why: nil, exits: [])
    expect(portfolio.decisions.count).to eq(2)
  end

  def upload(side, shares, at)
    FxRateHistory.find_or_create_by!(base_currency: "USD", quote_currency: "MXN", rate_date: at.to_date) { |rate| rate.rate = 18 }
    row = { asset_symbol: "NVDA", side: side, shares: shares.to_s, price_per_share: "150", currency: "USD", executed_at: at.iso8601, external_id: SecureRandom.uuid }
    expect(Trading::UseCases::ImportTrades.call(user: user.reload, rows: [ row ], dry_run: false)).to be_success
  end

  def keep(price) = Trading::UseCases::KeepHolding.call(portfolio: portfolio, asset: asset, params: { reason: "x", exit_price: price })

  it "ends them when the sale is uploaded too, and gives them back when that sale was a mistake" do
    portfolio
    upload("buy", 10, 10.days.ago)
    keep("120")
    upload("sell", 10, 1.hour.ago)
    expect(portfolio.reload.exit_prices).to be_empty

    sale = portfolio.trades.sells.sole
    sale.update!(shares: 5)
    sale.position.resync_from_trades!
    expect(portfolio.reload.exit_prices.sole.price).to eq(120)
  end

  it "leaves a purchase confirmed before the old sale was recorded" do
    portfolio
    upload("buy", 10, 10.days.ago)
    keep("120")
    purchase = create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 200, reason: "Bajó", exit_side: "above", exit_price: 180)
    Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: purchase.id)

    upload("sell", 10, 3.days.ago)
    upload("buy", 2, 1.minute.ago)

    expect(portfolio.reload.exit_prices.sole.price).to eq(180)
    expect(Trading::UseCases::LoadAssetDecision.call(user: user, asset: asset)[:holding]).to have_attributes(why: purchase, last: nil)
  end

  it "ends the exit of a purchase sold the same day, when the file only says the day" do
    portfolio
    purchase = create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 200, reason: "Bajó", exit_side: "above", exit_price: 180)
    Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: purchase.id)
    day = LocalDay.today.beginning_of_day
    upload("buy", 2, day)
    upload("sell", 2, day)
    expect(portfolio.reload.exit_prices).to be_empty

    upload("buy", 1, day)
    expect(Trading::UseCases::LoadAssetDecision.call(user: user, asset: asset)[:holding].why).to be_nil
  end

  it "does not end what was said about the new holding when the old one is corrected" do
    portfolio
    upload("buy", 10, 10.days.ago)
    upload("sell", 10, 5.days.ago)
    portfolio.positions.sole.update!(closed_at: 5.days.ago)
    upload("buy", 2, 4.days.ago)
    keep("120")

    portfolio.positions.closed.sole.resync_from_trades!
    expect(Trading::UseCases::LoadAssetDecision.call(user: user, asset: asset)[:holding].last).to be_keep
  end
end
