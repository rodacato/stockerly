require "rails_helper"

RSpec.describe MarketData::UseCases::LoadAssetDetail do
  let!(:asset) { create(:asset, symbol: "AAPL", name: "Apple Inc.", current_price: 227.44) }

  describe ".call" do
    context "when asset exists with fundamentals" do
      let!(:overview) { create(:asset_fundamental, asset: asset, period_label: "OVERVIEW") }

      it "returns Success with asset, presenter and has_fundamentals true" do
        result = described_class.call(symbol: "AAPL")

        expect(result).to be_success
        data = result.value!
        expect(data[:asset]).to eq(asset)
        expect(data[:presenter]).to be_a(MarketData::Domain::FundamentalPresenter)
        expect(data[:has_fundamentals]).to be(true)
      end

      # D116: reading the calculated row alone hid every metric only the overview carries.
      it "reads the calculated row first and fills its gaps from the overview" do
        overview.update!(metrics: overview.metrics.merge("operating_margin" => "0.33"))
        create(:asset_fundamental, asset: asset, period_label: "CALCULATED", source: "calculated",
          metrics: { "operating_margin" => "0.25", "debt_to_equity" => "1.1" })

        presenter = described_class.call(symbol: "AAPL").value![:presenter]

        expect(presenter.metric("operating_margin")).to eq("0.25")
        expect(presenter.metric("debt_to_equity")).to eq("1.1")
        expect(presenter.metric("beta")).to eq("1.24")
        expect(presenter.pe_ratio).to eq((227.44 / 6.07).round(2))
      end

      it "is case-insensitive for symbol lookup" do
        result = described_class.call(symbol: "aapl")

        expect(result).to be_success
        expect(result.value![:asset]).to eq(asset)
      end
    end

    context "when asset exists without fundamentals" do
      it "returns Success with has_fundamentals false" do
        result = described_class.call(symbol: "AAPL")

        expect(result).to be_success
        data = result.value!
        expect(data[:asset]).to eq(asset)
        expect(data[:has_fundamentals]).to be(false)
      end
    end

    context "when asset is a stock with price history" do
      let!(:fundamental) do
        create(:asset_fundamental, asset: asset, period_label: "OVERVIEW",
               metrics: { "eps" => "6.07" })
      end

      it "includes pe_history for stock assets" do
        create(:asset_price_history, asset: asset, date: 5.days.ago.to_date, close: 200.0)
        create(:asset_price_history, asset: asset, date: 3.days.ago.to_date, close: 210.0)

        result = described_class.call(symbol: "AAPL")
        data = result.value!

        expect(data[:pe_history]).to be_an(Array)
        expect(data[:pe_history].size).to eq(2)
        expect(data[:pe_history].first[:pe_ratio]).to be_present
      end

      # D116: the EPS lives in the overview, and reading the calculated row alone blanked the chart.
      it "draws the P/E history from the overview's EPS when a calculated row exists" do
        create(:asset_fundamental, asset: asset, period_label: "CALCULATED", source: "calculated",
          metrics: { "net_margin" => "0.25" })
        create(:asset_price_history, asset: asset, date: 5.days.ago.to_date, close: 200.0)
        create(:asset_price_history, asset: asset, date: 3.days.ago.to_date, close: 210.0)

        expect(described_class.call(symbol: "AAPL").value![:pe_history].size).to eq(2)
      end
    end

    context "when asset is crypto" do
      it "never fills a coin's gaps from an equity row" do
        btc = create(:asset, symbol: "BTC", asset_type: :crypto, current_price: 60_000)
        create(:asset_fundamental, asset: btc, period_label: "CRYPTO_MARKET", metrics: { "ath_price" => "73750" })
        create(:asset_fundamental, asset: btc, period_label: "OVERVIEW", metrics: { "beta" => "1.8" })

        presenter = described_class.call(symbol: "BTC").value![:presenter]

        expect(presenter.metric("ath_price")).to eq("73750")
        expect(presenter.metric("beta")).to be_nil
      end
    end

    context "when asset is fixed income" do
      let!(:cetes) do
        create(:asset, :fixed_income, symbol: "CETES_28D", name: "CETES 28 Days",
               yield_rate: 11.15, face_value: 10.0, maturity_date: 20.days.from_now.to_date)
      end

      it "returns asset with yield_data" do
        result = described_class.call(symbol: "CETES_28D")

        expect(result).to be_success
        data = result.value!
        expect(data[:asset]).to eq(cetes)
        expect(data[:yield_data]).to be_a(Hash)
        expect(data[:yield_data][:days_to_maturity]).to eq(20)
        expect(data[:yield_data][:discount_price]).to be_present
        expect(data[:yield_data][:total_return_100]).to be_present
      end

      it "prices the term when the instrument carries no maturity, as the sync leaves it, or one already past" do
        [ nil, 40.days.ago.to_date ].each do |maturity|
          cetes.update!(yield_rate: 7.5, maturity_date: maturity)
          data = described_class.call(symbol: "CETES_28D").value![:yield_data]

          expect(data[:discount_price]).to be_within(0.001).of(9.942)
          expect(data[:total_return_100]).to be_positive
          expect(data[:days_to_maturity]).to eq(0)
        end
      end

      it "sets has_fundamentals to false" do
        result = described_class.call(symbol: "CETES_28D")

        expect(result.value![:has_fundamentals]).to be(false)
      end
    end

    context "has_statements flag" do
      it "is true when financial statements exist" do
        create(:financial_statement, asset: asset, statement_type: :income_statement,
               period_type: :annual, fiscal_date_ending: Date.new(2024, 9, 28),
               fiscal_year: 2024, data: { "total_revenue" => "1" })

        expect(described_class.call(symbol: "AAPL").value![:has_statements]).to be(true)
      end

      it "is false when no statements exist" do
        expect(described_class.call(symbol: "AAPL").value![:has_statements]).to be(false)
      end

      it "is omitted for fixed-income assets (yield card replaces tabs)" do
        cetes = create(:asset, :fixed_income, symbol: "CETES_28D")

        expect(described_class.call(symbol: cetes.symbol).value!).not_to have_key(:has_statements)
      end
    end

    context "the technical reading" do
      it "derives the state and its source from recent observations" do
        create(:technical_observation, asset: asset, observation_type: "bb_upper_breached", observed_at: 2.days.ago)
        create(:technical_observation, asset: asset, observation_type: "ma200_crossed_above", observed_at: 1.day.ago)

        data = described_class.call(symbol: "AAPL").value!

        expect(data[:state]).to eq(:stretched)
        expect(data[:state_source].observation_type).to eq("bb_upper_breached")
      end

      it "ignores observations older than the 30-day window" do
        create(:technical_observation, asset: asset, observation_type: "bb_upper_breached", observed_at: 45.days.ago)

        data = described_class.call(symbol: "AAPL").value!

        expect(data[:recent_observations]).to be_empty
        expect(data[:state]).to eq(:neutral)
      end

      it "is present for fixed income, whose verdict card renders too" do
        cetes = create(:asset, :fixed_income, symbol: "CETES_182D")

        data = described_class.call(symbol: cetes.symbol).value!

        expect(data[:state]).to eq(:neutral)
        expect(data).to have_key(:market_context)
        expect(data[:recent_observations]).to be_empty
      end
    end

    context "when asset does not exist" do
      it "returns Failure with :not_found" do
        result = described_class.call(symbol: "INVALID")

        expect(result).to be_failure
        expect(result.failure[0]).to eq(:not_found)
      end
    end

    # S11 #144: "Acerca de la empresa / Ficha" reads the descriptive fields
    # from the OVERVIEW row (not the CALCULATED one). Exposed as
    # :company_overview so the partial doesn't have to query AR directly.
    context "company_overview payload" do
      it "exposes the OVERVIEW metrics hash for a stock with an overview row" do
        create(:asset_fundamental, asset: asset, period_label: "OVERVIEW",
               metrics: { "description" => "Apple makes phones.", "sector" => "Technology" })

        data = described_class.call(symbol: "AAPL").value!

        expect(data[:company_overview]).to be_present
        expect(data[:company_overview]["description"]).to eq("Apple makes phones.")
        expect(data[:company_overview]["sector"]).to eq("Technology")
      end

      it "returns nil when no OVERVIEW row exists" do
        data = described_class.call(symbol: "AAPL").value!
        expect(data[:company_overview]).to be_nil
      end

      it "returns nil for crypto assets (no company behind them)" do
        btc = create(:asset, symbol: "BTC", asset_type: :crypto, current_price: 60_000)
        create(:asset_fundamental, asset: btc, period_label: "OVERVIEW",
               metrics: { "description" => "Should not surface" })

        data = described_class.call(symbol: "BTC").value!
        expect(data[:company_overview]).to be_nil
      end

      it "is omitted for fixed_income assets entirely" do
        create(:asset, :fixed_income, symbol: "CETES_91D")
        data = described_class.call(symbol: "CETES_91D").value!
        expect(data).not_to have_key(:company_overview)
      end
    end
  end
end
