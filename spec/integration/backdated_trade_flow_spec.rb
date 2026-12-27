require "rails_helper"

# End to end: the sheet accepts a trade I made days ago, and the history it
# lands in stops describing a portfolio that did not include it.
RSpec.describe "Recording a trade I made days ago", type: :request do
  let(:user) { create(:user, preferred_currency: "MXN", onboarded_at: Time.current) }
  let(:portfolio) do
    (user.portfolio || create(:portfolio, user: user))
      .tap { |p| p.update!(inception_date: 30.days.ago.to_date) }
  end

  before do
    EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::RebuildSnapshotsOnBackdatedTrade)
    login_as(user)
  end

  it "rebuilds the days that predated it" do
    asset = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 10)
    create(:asset_price_history, asset: asset, date: 5.days.ago.to_date, close: 10)
    portfolio.snapshots.create!(date: 5.days.ago.to_date, currency: "MXN",
                                total_value: 0)

    perform_enqueued_jobs do
      post trades_path, params: {
        trade: { asset_symbol: "WALMEX", side: "buy", shares: 100,
                 price_per_share: 10, executed_at: 5.days.ago.to_date.to_s }
      }
    end

    expect(portfolio.snapshots.find_by(date: 5.days.ago.to_date).total_value).to eq(1_000)
  end

  describe "what Compras says before the history is valued again" do
    before do
      %w[TradeExecuted TradeUpdated TradeDeleted].each { |event| EventBus.subscribe(Trading::Events.const_get(event), Trading::Handlers::OutdateSnapshots) }
      asset = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 10)
      create(:trade, portfolio: portfolio, asset: asset, position: create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10), side: :buy, shares: 100, price_per_share: 10, currency: "MXN", executed_at: 6.days.ago)
      (0..5).each { |back| create(:portfolio_snapshot, portfolio: portfolio, date: back.days.ago.to_date, currency: "MXN", total_value: 1_000) }
    end

    def history
      get holdings_path
      response.parsed_body.at_css("[aria-labelledby=con_el_tiempo]").text.squish
    end

    def buy_on(date) = post(trades_path, params: { trade: { asset_symbol: "WALMEX", side: "buy", shares: 100, price_per_share: 10, executed_at: date.to_s } })

    it "states no loss after a purchase of days ago, nor of today" do
      buy_on(3.days.ago.to_date)
      expect(history).to include("valía 1,000: en ese tiempo quedaste igual", "no metiste ni sacaste nada")
      buy_on(LocalDay.today)
      expect(history).to include("en ese tiempo quedaste igual")
    end

    it "leaves out the days a purchase was moved away from" do
      patch trade_path(Trade.sole), params: { trade: { executed_at: 1.day.ago.to_date.to_s } }
      get holdings_path
      expect(response.parsed_body.at_css("[aria-labelledby=con_el_tiempo]")).to be_nil
    end

    it "values today again at the end of the day" do
      buy_on(LocalDay.today)
      expect { TakeSnapshotsJob.perform_now }.to change { portfolio.snapshots.current.find_by(date: Date.current)&.total_value }.from(nil).to(2_000)
      expect(history).to include("metiste 1,000 más", "valía 2,000: en ese tiempo quedaste igual")
    end

    it "values at night the days a late price left out" do
      buy_on(3.days.ago.to_date)
      create(:asset_price_history, asset: Asset.sole, date: 10.days.ago.to_date, close: 10)
      expect { TakeSnapshotsJob.perform_now }.to change { portfolio.snapshots.current.count }.from(2).to(6)
      expect(portfolio.snapshots.current.find_by(date: 1.day.ago.to_date).total_value).to eq(2_000)
    end

    it "values at night only the outdated days, even when today has no price" do
      portfolio.snapshots.find_by(date: Date.current).delete
      portfolio.snapshots.find_by(date: 4.days.ago.to_date).update!(outdated: true, total_value: 1)
      portfolio.snapshots.find_by(date: 2.days.ago.to_date).update!(total_value: 1_234)
      create(:asset_price_history, asset: Asset.sole, date: 10.days.ago.to_date, close: 10)
      create(:position, portfolio: portfolio, asset: create(:asset, symbol: "NEW", currency: "MXN", current_price: nil), shares: 1)

      expect { TakeSnapshotsJob.perform_now }.to raise_error(Trading::Domain::MissingPrice)
      expect(portfolio.snapshots.find_by(date: 4.days.ago.to_date).total_value).to eq(1_000)
      expect(portfolio.snapshots.find_by(date: 2.days.ago.to_date).total_value).to eq(1_234)
    end

    it "values the days of someone who also holds CETES" do
      cetes = create(:asset, symbol: "CETES_28D", asset_type: :fixed_income, currency: "MXN", current_price: 10)
      create(:trade, portfolio: portfolio, asset: cetes, side: :buy, shares: 50, price_per_share: 10, currency: "MXN", executed_at: 6.days.ago)
      create(:asset_price_history, asset: Asset.find_by(symbol: "WALMEX"), date: 10.days.ago.to_date, close: 10)
      Trading::UseCases::RebuildSnapshots.call(portfolio: portfolio, from: 5.days.ago.to_date)

      expect(portfolio.snapshots.find_by(date: 3.days.ago.to_date).total_value).to eq(1_500)
    end

    it "compares today with no yesterday it has not valued again" do
      expect(portfolio.yesterday_snapshot).to be_present
      delete trade_path(Trade.sole)
      expect(portfolio.reload.yesterday_snapshot).to be_nil
    end
  end

  it "refuses a trade dated in the future, in es-MX" do
    create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 10)

    post trades_path, params: {
      trade: { asset_symbol: "WALMEX", side: "buy", shares: 100,
               price_per_share: 10, executed_at: 30.days.from_now.to_date.to_s }
    }

    expect(Trade.count).to eq(0)
    expect(flash[:alert]).to eq(I18n.t("dry_validation.errors.future_trade_date"))
  end
end
