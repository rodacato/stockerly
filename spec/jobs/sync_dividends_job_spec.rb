require "rails_helper"

RSpec.describe SyncDividendsJob, type: :job do
  let(:gateway) { instance_double(MarketData::Gateways::AlpacaGateway) }
  let(:asset) { create(:asset, :stock) }
  let(:portfolio) { create(:portfolio) }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset, status: :open) }

  before do
    create(:integration, provider_name: "Alpaca", api_key_encrypted: "PKID:secret")
    allow(MarketData::Gateways::AlpacaGateway).to receive(:new).and_return(gateway)
  end

  it "syncs dividends for assets with open positions" do
    create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10,
                   executed_at: Date.new(2026, 3, 1))
    dividend_data = [
      { ex_date: Date.new(2026, 3, 15), pay_date: Date.new(2026, 3, 30),
        amount_per_share: 0.50, currency: "USD" }
    ]
    allow(gateway).to receive(:fetch_dividends).with(asset.symbol)
      .and_return(Dry::Monads::Success(dividend_data))

    expect { described_class.perform_now }.to change(Dividend, :count).by(1)
      .and change(DividendPayment, :count).by(1)
  end

  it "skips assets when the chain has nothing to offer" do
    allow(gateway).to receive(:fetch_dividends)
      .and_return(Dry::Monads::Failure([ :not_found, "no dividends" ]))
    allow(PythonRunner).to receive(:call)
      .and_return(Dry::Monads::Failure([ :not_found, "no dividends" ]))

    expect { described_class.perform_now }.not_to change(Dividend, :count)
  end

  context "when Yahoo answers, which reports no currency" do
    before do
      allow(gateway).to receive(:fetch_dividends).and_return(Dry::Monads::Failure([ :unavailable, "down" ]))
      allow(PythonRunner).to receive(:call)
        .and_return(Dry::Monads::Success([ { "date" => "2026-03-15", "amount" => 0.25 } ]))
    end

    it "stores a US stock's dividend in dollars" do
      described_class.perform_now

      expect(asset.dividends.pluck(:currency)).to eq([ "USD" ])
    end

    it "stores a BMV stock's dividend in pesos" do
      bmv = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", country: "MX", exchange: "BMV")
      create(:position, portfolio: portfolio, asset: bmv, status: :open)

      described_class.perform_now

      expect(bmv.dividends.pluck(:currency)).to eq([ "MXN" ])
    end
  end

  it "publishes DividendsSynced event" do
    dividend_data = [
      { ex_date: Date.new(2026, 4, 1), pay_date: nil,
        amount_per_share: 1.25, currency: "USD" }
    ]
    allow(gateway).to receive(:fetch_dividends)
      .and_return(Dry::Monads::Success(dividend_data))

    handler = class_double(MarketData::Handlers::LogDividendsSync, call: nil)
    EventBus.subscribe(MarketData::Events::DividendsSynced, handler)

    described_class.perform_now

    expect(handler).to have_received(:call).with(an_instance_of(MarketData::Events::DividendsSynced))
  end

  # Entitlement is settled on the ex-date. The job used to read the open
  # position, which is the holding as it stands now — wrong in both directions
  # (#305), and these are the two sides of it.
  describe "who is entitled" do
    # Dates are relative: the job only asks about assets closed inside its
    # 90-day window, so fixed dates would pass today and rot by next year.
    let(:ex_date) { 30.days.ago.to_date }
    let(:dividend_data) do
      [ { ex_date: ex_date, pay_date: ex_date + 15.days,
          amount_per_share: 0.50, currency: "USD" } ]
    end

    before do
      allow(gateway).to receive(:fetch_dividends).and_return(Dry::Monads::Success(dividend_data))
    end

    it "pays nothing for shares bought after the ex-date" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10,
                     executed_at: ex_date + 5.days)

      expect { described_class.perform_now }.not_to change(DividendPayment, :count)
    end

    it "pays nothing for shares bought on the ex-date itself" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10, executed_at: ex_date + 15.hours)

      expect { described_class.perform_now }.not_to change(DividendPayment, :count)
    end

    it "still pays the shares sold on the ex-date itself" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10, executed_at: ex_date - 10.days)
      create(:trade, portfolio: portfolio, asset: asset, side: :sell, shares: 10, executed_at: ex_date + 15.hours)

      described_class.perform_now

      expect(DividendPayment.sole.shares_held).to eq(10)
    end

    it "pays a position that held through the ex-date and has since closed" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10,
                     executed_at: ex_date - 10.days)
      create(:trade, portfolio: portfolio, asset: asset, side: :sell, shares: 10,
                     executed_at: ex_date + 5.days)
      position.update!(status: :closed, shares: 0, closed_at: ex_date + 5.days)

      expect { described_class.perform_now }.to change(DividendPayment, :count).by(1)
      expect(DividendPayment.last.shares_held).to eq(10)
    end

    it "counts only the shares held on the ex-date, not the ones added after" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10,
                     executed_at: ex_date - 10.days)
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 40,
                     executed_at: ex_date + 5.days)

      described_class.perform_now

      expect(DividendPayment.last.shares_held).to eq(10)
      expect(DividendPayment.last.total_amount).to eq(5.00)
    end

    it "follows the trades noted, added to or deleted after the dividend was known" do
      described_class.perform_now
      late = create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10, executed_at: ex_date - 10.days)
      described_class.perform_now
      expect(DividendPayment.sole).to have_attributes(shares_held: 10, total_amount: 5)

      more = create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 4, executed_at: ex_date - 5.days)
      described_class.perform_now
      expect(DividendPayment.sole).to have_attributes(shares_held: 14, total_amount: 7)

      [ late, more ].each(&:discard!)
      described_class.perform_now
      expect(DividendPayment.count).to eq(0)
    end

    it "takes the payment back when the trade is moved past the ex-date" do
      trade = create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10, executed_at: ex_date - 10.days)
      described_class.perform_now
      trade.update!(executed_at: ex_date + 1.day)

      expect { described_class.perform_now }.to change(DividendPayment, :count).from(1).to(0)
    end

    it "pays nothing for what only the rounding of a split left" do
      [ [ :buy, 5 ], [ :buy, 5 ], [ :sell, 10 ] ].each { |side, shares| create(:trade, portfolio: portfolio, asset: asset, side: side, shares: shares, executed_at: ex_date - 10.days) }
      Trading::Domain::SplitAdjuster.new(asset_id: asset.id, ex_date: ex_date + 20.days, ratio_from: 3, ratio_to: 1).adjust!

      expect { described_class.perform_now }.not_to change(DividendPayment, :count)
    end

    it "keeps to the shares of that day after a split, unless the amount is already in today's" do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 10, executed_at: ex_date - 10.days)
      Trading::Domain::SplitAdjuster.new(asset_id: asset.id, ex_date: ex_date + 20.days, ratio_from: 1, ratio_to: 10).adjust!
      described_class.perform_now
      expect(DividendPayment.sole).to have_attributes(shares_held: 10, total_amount: 5)

      adjusted = dividend_data.map { |data| data.merge(amount_per_share: 0.05, split_adjusted: true) }
      allow(gateway).to receive(:fetch_dividends).and_return(Dry::Monads::Success(adjusted))
      described_class.perform_now
      expect(DividendPayment.sole).to have_attributes(shares_held: 100, total_amount: 5)
    end
  end

  it "does not duplicate existing dividends" do
    create(:dividend, asset: asset, ex_date: Date.new(2026, 5, 1), amount_per_share: 0.30)

    dividend_data = [
      { ex_date: Date.new(2026, 5, 1), pay_date: nil,
        amount_per_share: 0.30, currency: "USD" }
    ]
    allow(gateway).to receive(:fetch_dividends)
      .and_return(Dry::Monads::Success(dividend_data))

    expect { described_class.perform_now }.not_to change(Dividend, :count)
  end
end
