require "rails_helper"

RSpec.describe "Exit prices outlive the trades around them" do
  let(:user) { create(:user, preferred_currency: "USD") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:asset) { create(:asset, symbol: "NVDA", current_price: 150) }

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
end
