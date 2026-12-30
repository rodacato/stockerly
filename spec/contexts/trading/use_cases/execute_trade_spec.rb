require "rails_helper"

RSpec.describe Trading::UseCases::ExecuteTrade do
  let(:user) { create(:user) }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "AAPL") }

  let(:buy_params) do
    {
      asset_symbol: "AAPL",
      side: "buy",
      shares: 10.0,
      price_per_share: 150.0
    }
  end

  describe "buy trades" do
    it "creates trade and new position when no open position" do
      result = described_class.call(user: user, params: buy_params)

      expect(result).to be_success
      trade = result.value!
      expect(trade.side).to eq("buy")
      expect(trade.shares).to eq(10.0)
      expect(trade.price_per_share).to eq(150.0)
      expect(trade.position).to be_present
      expect(trade.position.status).to eq("open")
      expect(trade.position.shares).to eq(10.0)
    end

    it "leaves maturity_date nil for stock positions even when supplied" do
      result = described_class.call(
        user: user,
        params: buy_params.merge(maturity_date: 28.days.from_now.to_date.iso8601)
      )
      expect(result).to be_success
      expect(result.value!.position.maturity_date).to be_nil
    end

    it "adds shares to existing open position" do
      position = create(:position, portfolio: portfolio, asset: asset, shares: 5.0, avg_cost: 140.0, status: :open)

      result = described_class.call(user: user, params: buy_params)

      expect(result).to be_success
      position.reload
      expect(position.shares).to eq(15.0)
    end
  end

  describe "fixed-income trades (#29 JTBD #3)" do
    # CETES are MXN-only; pin the user to MXN so this spec exercises the
    # maturity_date flow rather than the FX-resolution branch (covered in
    # the currency/fx_rate describe block below and in fx_rate_resolver_spec).
    let(:user) { create(:user, preferred_currency: "MXN") }
    let!(:portfolio) { create(:portfolio, user: user) }
    let!(:cetes) { create(:asset, :fixed_income, symbol: "CETES_28D") }
    let(:maturity) { 28.days.from_now.to_date }

    let(:cetes_buy_params) do
      {
        asset_symbol: "CETES_28D",
        side: "buy",
        shares: 100.0,
        price_per_share: 9.85,
        maturity_date: maturity.iso8601
      }
    end

    it "persists maturity_date onto the new position" do
      result = described_class.call(user: user, params: cetes_buy_params)
      expect(result).to be_success
      expect(result.value!.position.maturity_date).to eq(maturity)
    end

    it "creates a NEW position on reinvestment (lot-separation, #29 HIGH)" do
      # CETES rolls — each weekly auction is a new lot with its own
      # maturity_date. A second buy of CETES_28D must NOT merge into the
      # earlier lot, otherwise the new maturity is silently dropped (the
      # exact bug Gemini flagged on PR #61 round 1).
      earlier_maturity = 14.days.from_now.to_date
      later_maturity = 91.days.from_now.to_date

      earlier_position = create(
        :position,
        portfolio: portfolio,
        asset: cetes,
        shares: 50.0,
        avg_cost: 9.85,
        maturity_date: earlier_maturity
      )

      result = described_class.call(
        user: user,
        params: cetes_buy_params.merge(maturity_date: later_maturity.iso8601)
      )

      expect(result).to be_success
      new_position = result.value!.position

      # New Position with its own maturity
      expect(new_position).not_to eq(earlier_position)
      expect(new_position.maturity_date).to eq(later_maturity)
      expect(new_position.shares).to eq(100.0)

      # The earlier position is left intact — its maturity_date and share
      # count are not touched by the new trade.
      earlier_position.reload
      expect(earlier_position.maturity_date).to eq(earlier_maturity)
      expect(earlier_position.shares).to eq(50.0)
    end

    it "still merges non-fixed-income trades into existing positions (regression guard)" do
      # Stocks/crypto/etfs continue to merge as before — only fixed_income
      # breaks the merge default.
      stock = create(:asset, :stock, symbol: "MSFT")
      stock_position = create(:position, portfolio: portfolio, asset: stock, shares: 5.0, avg_cost: 100.0)

      result = described_class.call(
        user: user,
        params: {
          asset_symbol: "MSFT",
          side: "buy",
          shares: 3.0,
          price_per_share: 110.0,
          fx_rate_at_execution: 17.5
        }
      )

      expect(result).to be_success
      expect(result.value!.position).to eq(stock_position)
      expect(stock_position.reload.shares).to eq(8.0)
    end

    it "rejects the trade when maturity_date is missing" do
      result = described_class.call(user: user, params: cetes_buy_params.except(:maturity_date))
      expect(result).to be_failure
      expect(result.failure[0]).to eq(:validation)
      expect(result.failure[1][:maturity_date]).to include("es obligatoria en renta fija")
    end
  end

  describe "sell trades" do
    let!(:position) { create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 140.0, status: :open) }

    let(:sell_params) do
      {
        asset_symbol: "AAPL",
        side: "sell",
        shares: 5.0,
        price_per_share: 160.0
      }
    end

    it "reduces shares on existing position" do
      result = described_class.call(user: user, params: sell_params)

      expect(result).to be_success
      position.reload
      expect(position.shares).to eq(5.0)
      expect(position.status).to eq("open")
    end

    it "closes position when selling all shares" do
      result = described_class.call(user: user, params: sell_params.merge(shares: 10.0))

      expect(result).to be_success
      position.reload
      expect(position.status).to eq("closed")
      expect(position.shares).to eq(0.0)
      expect(position.closed_at).to be_present
    end

    it "fails when no open position exists" do
      position.update!(status: :closed, shares: 0)

      result = described_class.call(user: user, params: sell_params)

      expect(result).to be_failure
      expect(result.failure).to eq([ :insufficient_shares, "Not enough shares to sell" ])
    end

    it "fails when selling more shares than owned" do
      result = described_class.call(user: user, params: sell_params.merge(shares: 20.0))

      expect(result).to be_failure
      expect(result.failure).to eq([ :insufficient_shares, "Not enough shares to sell" ])
    end
  end

  describe "a sale dated in the past" do
    def record(side, shares, date)
      described_class.call(user: user, params: { asset_symbol: "AAPL", side: side, shares: shares, price_per_share: 10.0, executed_at: date })
    end

    it "is refused when the shares were bought later" do
      record("buy", 10.0, "2026-05-20")

      expect(record("sell", 5.0, "2026-05-01").failure.first).to eq(:insufficient_shares)
      expect(Trade.sells).to be_empty
    end

    it "is refused even one day before" do
      record("buy", 10.0, "2026-05-02")

      expect(record("sell", 10.0, "2026-05-01")).to be_failure
    end

    it "counts in the average cost when the purchase of that day has an hour" do
      described_class.call(user: user, params: { asset_symbol: "AAPL", side: "buy", shares: 10.0, price_per_share: 100.0, executed_at: "2026-05-20T15:00" })
      position = record("sell", 4.0, "2026-05-20").value!.position
      described_class.call(user: user, params: { asset_symbol: "AAPL", side: "buy", shares: 6.0, price_per_share: 200.0, executed_at: "2026-05-21" })

      position.reload.recalculate_avg_cost!
      expect(position.avg_cost).to eq(150)
    end

    it "leaves the order of other days as it was" do
      at = ->(side, shares, price, date) { described_class.call(user: user, params: { asset_symbol: "AAPL", side: side, shares: shares, price_per_share: price, executed_at: date }).value!.position }
      at.call("buy", 10.0, 100.0, "2026-05-01")
      at.call("sell", 5.0, 100.0, "2026-05-10")
      at.call("buy", 5.0, 200.0, "2026-05-10")
      at.call("buy", 5.0, 150.0, "2026-05-20T15:00")
      position = at.call("sell", 12.0, 150.0, "2026-05-20").reload

      position.recalculate_avg_cost!
      expect(position.avg_cost).to eq(150)
    end

    it "takes shares held without a recorded purchase" do
      create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10)
      record("buy", 10.0, "2026-05-20")

      expect(record("sell", 50.0, "2026-05-21")).to be_success
    end

    it "is accepted on the day of the purchase, whatever hour that has" do
      record("buy", 10.0, "2026-05-20T15:00")

      expect(record("sell", 4.0, "2026-05-20")).to be_success
      expect(record("sell", 6.0, "2026-05-21")).to be_success
    end

    it "leaves the purchase of that day free to be corrected" do
      record("buy", 10.0, "2026-05-20T15:00")

      expect(record("sell", 4.0, "2026-05-20").value!.position.reload.refusal).to be_nil
    end

    it "is accepted when the purchase was that evening in Mexico" do
      record("buy", 10.0, "2026-05-20T20:00-06:00")

      expect(record("sell", 10.0, "2026-05-20")).to be_success
    end

    it "takes the lot of fixed income that was held by then" do
      create(:asset, :fixed_income, symbol: "CETES_28D")
      cetes = ->(side, date) { described_class.call(user: user, params: { asset_symbol: "CETES_28D", side: side, shares: 10.0, price_per_share: 9.9, executed_at: date, maturity_date: 1.year.from_now.to_date.to_s }) }
      cetes.call("buy", "2026-06-01")
      older = cetes.call("buy", "2026-05-01").value!.position

      expect(cetes.call("sell", "2026-05-15").value!.position).to eq(older)
    end
  end

  describe "a trade from before a split already applied" do
    def buy(date) = described_class.call(user: user, params: buy_params.merge(shares: 2.0, price_per_share: 1_000.0, executed_at: date)).value!

    before { Trading::Domain::SplitAdjuster.new(asset_id: asset.id, ex_date: Date.new(2026, 5, 10), ratio_from: 1, ratio_to: 10).adjust! }

    it "is saved in today's shares, as one typed before the split was known" do
      expect(buy("2026-05-09")).to have_attributes(shares: 20, price_per_share: 100, total_amount: 2_000)
      expect(portfolio.positions.sole).to have_attributes(shares: 20, avg_cost: 100)
    end

    it "closes the holding when all of it was sold before a split that leaves fractions" do
      [ [ 3, 1 ], [ 3, 2 ] ].each_with_index do |(from, to), index|
        other = create(:asset, :stock, symbol: "RS#{index}")
        trade = ->(side, date) { described_class.call(user: user, params: { asset_symbol: other.symbol, side: side, shares: 10.0, price_per_share: 9.0, executed_at: date }) }
        trade.call("buy", "2026-01-10")
        Trading::Domain::SplitAdjuster.new(asset_id: other.id, ex_date: Date.new(2026, 5, 10), ratio_from: from, ratio_to: to).adjust!

        expect(trade.call("sell", "2026-02-10").value!.position.reload).to have_attributes(status: "closed", shares: 0)
      end
    end

    it "is converted again when a wrong day is corrected across the split" do
      trade = buy("2026-05-09")
      move = ->(date) { Trading::UseCases::UpdateTrade.call(user: user, params: { trade_id: trade.id, shares: trade.reload.shares.to_f, price_per_share: trade.price_per_share.to_f, executed_at: date }).value! }

      expect(move.call("2026-05-12")).to have_attributes(shares: 2, price_per_share: 1_000, total_amount: 2_000)
      expect(move.call("2026-05-09")).to have_attributes(shares: 20, price_per_share: 100)
      expect(portfolio.positions.sole.shares).to eq(20)
    end

    it "stays as typed from the day of the split on" do
      expect(buy("2026-05-10")).to have_attributes(shares: 2, price_per_share: 1_000)
    end
  end

  describe "event publishing" do
    it "publishes TradeExecuted event" do
      handler = class_double(Trading::Handlers::RecalculateAvgCostOnTrade, call: nil).as_stubbed_const
      EventBus.subscribe(Trading::Events::TradeExecuted, handler)

      result = described_class.call(user: user, params: buy_params)

      expect(result).to be_success
      expect(handler).to have_received(:call).with(an_instance_of(Trading::Events::TradeExecuted))
    end
  end

  describe "edge cases" do
    it "uses current time when executed_at not provided" do
      result = described_class.call(user: user, params: buy_params)

      expect(result).to be_success
      expect(result.value!.executed_at).to be_within(5.seconds).of(Time.current)
    end

    it "fails with invalid params" do
      result = described_class.call(user: user, params: { asset_symbol: "", side: "buy", shares: -1.0, price_per_share: 0.0 })

      expect(result).to be_failure
      expect(result.failure.first).to eq(:validation)
    end

    it "fails when user has no portfolio" do
      portfolio.destroy!
      user.reload

      result = described_class.call(user: user, params: buy_params)

      expect(result).to be_failure
      expect(result.failure).to eq([ :not_found, "Portfolio not found" ])
    end
  end

  describe "currency and fx_rate capture (#42, #405)" do
    # Branch coverage lives in spec/contexts/trading/domain/execution_rate_spec.rb.
    # These cover what the use case alone owns: deriving currency from the asset,
    # propagating the override, and persisting a rate captured against MXN rather
    # than against whatever the user happens to prefer.
    let(:mx_user) { create(:user, preferred_currency: "MXN") }
    let!(:mx_portfolio) { create(:portfolio, user: mx_user) }

    it "derives currency from the asset and persists fx_rate when currencies match" do
      create(:asset, :mexican, symbol: "WALMEX.MX")

      result = described_class.call(
        user: mx_user,
        params: buy_params.merge(asset_symbol: "WALMEX.MX")
      )

      expect(result).to be_success
      trade = result.value!
      expect(trade.currency).to eq("MXN")
      expect(trade.fx_rate_at_execution).to eq(BigDecimal(1))
    end

    it "passes through the explicit override from params" do
      create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17.5)
      expect(MarketData::Gateways::FxRatesGateway).not_to receive(:new)

      result = described_class.call(
        user: mx_user,
        params: buy_params.merge(fx_rate_at_execution: 18.42)
      )

      expect(result).to be_success
      expect(result.value!.fx_rate_at_execution).to eq(BigDecimal("18.42"))
    end

    it "persists the FIX of the day the trade executed" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: 2.days.ago.to_date, rate: 17.5, source: "banxico")

      result = described_class.call(user: mx_user, params: buy_params.merge(executed_at: 1.day.ago.to_date.iso8601))

      expect(result).to be_success
      expect(result.value!.fx_rate_at_execution).to eq(BigDecimal("17.5"))
    end

    # The rate is captured against MXN whatever the user reads in, so the same
    # trade entered by a USD-preferring account stores the same number.
    it "captures against MXN even when the user prefers USD" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: 2.days.ago.to_date, rate: 17.5, source: "banxico")

      result = described_class.call(user: user, params: buy_params.merge(executed_at: 1.day.ago.to_date.iso8601))

      expect(result).to be_success
      expect(result.value!.fx_rate_at_execution).to eq(BigDecimal("17.5"))
    end

    # Refusing would mean a fresh instance whose FX history has not synced yet
    # could not record anything. NULL says "not known", which is true, and the
    # backfill fills it at the trade's own date.
    it "records the trade with a null rate when no FIX exists, rather than refusing it" do
      expect {
        result = described_class.call(user: mx_user, params: buy_params)
        expect(result).to be_success
        expect(result.value!.fx_rate_at_execution).to be_nil
      }.to change(Trade, :count).by(1)
    end
  end

  describe "contract changes for currency / fx_rate (#42)" do
    it "rejects unsupported currency values" do
      result = described_class.call(user: user, params: buy_params.merge(currency: "EUR"))

      expect(result).to be_failure
      expect(result.failure.first).to eq(:validation)
    end

    it "rejects non-positive fx_rate_at_execution" do
      result = described_class.call(user: user, params: buy_params.merge(fx_rate_at_execution: 0))

      expect(result).to be_failure
      expect(result.failure.first).to eq(:validation)
    end
  end

  # A trade in the asset's own currency stores a NULL rate and lets the backfill
  # repair it. One paid in another currency has no cost basis without the rate.
  describe "a trade paid in a currency other than the asset's" do
    let!(:mx_asset) { create(:asset, :mexican, :stock, symbol: "WALMEX.MX") }
    let(:mixed_params) do
      { asset_symbol: "WALMEX.MX", side: "buy", shares: 10.0, price_per_share: 3.5,
        currency: "USD", executed_at: "2026-03-10" }
    end

    it "is refused when no rate is known for that date" do
      result = described_class.call(user: user, params: mixed_params)

      expect(result).to be_failure
      expect(result.failure.first).to eq(:missing_fx_rate)
      expect(result.failure.last).to eq("USD")
    end

    it "writes nothing when it is refused" do
      expect { described_class.call(user: user, params: mixed_params) }.not_to change(Trade, :count)
      expect { described_class.call(user: user, params: mixed_params) }.not_to change(Position, :count)
    end

    # F2.9: paying in pesos needs no peso rate, but stating the cost in the
    # asset's dollars does; without it the trade was saved and the handler raised.
    it "is refused when the asset's own currency has no rate, writing nothing" do
      peso_paid = { asset_symbol: "AAPL", side: "buy", shares: 1.0, price_per_share: 3_000.0,
                    currency: "MXN", executed_at: "2026-03-10" }

      result = nil
      expect { result = described_class.call(user: user, params: peso_paid) }.not_to change(Trade, :count)
      expect(result.failure).to eq([ :missing_fx_rate, "USD" ])
    end

    it "is accepted once the rate exists" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 3, 10), rate: 19.0, source: "test")

      result = described_class.call(user: user, params: mixed_params)

      expect(result).to be_success
      expect(result.value!.currency).to eq("USD")
    end
  end

  it "asks at once about an exit the price had passed when the purchase is recorded" do
    asset = create(:asset, :stock, symbol: "GOOG", currency: "USD", current_price: 94, price_updated_at: Time.current)
    user.portfolio.exit_prices.create!(asset: asset, side: "below", price: 95)
    described_class.call(user: user, params: { asset_symbol: "GOOG", side: "buy", shares: 1.0, price_per_share: 94.0 })

    expect(ExitPrice.sole.crossed_price).to eq(94)
    expect(Notification.where(notifiable: ExitPrice.sole).count).to eq(1)
  end
end
