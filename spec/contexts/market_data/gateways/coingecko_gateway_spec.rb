require "rails_helper"

RSpec.describe MarketData::Gateways::CoingeckoGateway do
  subject(:gateway) { described_class.new(api_key: "test_key") }

  describe "#fetch_price" do
    context "when CoinGecko returns valid data" do
      before { stub_coingecko_prices }

      it "returns Success with parsed price data" do
        result = gateway.fetch_price("BTC")

        expect(result).to be_success
        data = result.value!
        expect(data[:symbol]).to eq("BTC")
        expect(data[:price]).to eq(64_231.0.to_d)
        expect(data[:market_cap]).to be_a(BigDecimal)
      end
    end

    context "when symbol is unknown" do
      it "returns Failure with :not_found" do
        result = gateway.fetch_price("UNKNOWN_COIN")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:not_found)
      end
    end

    context "when rate limited (429)" do
      before { stub_coingecko_rate_limited }

      it "returns Failure with :rate_limited" do
        result = gateway.fetch_price("BTC")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:rate_limited)
      end
    end

    context "when server error (500)" do
      before { stub_coingecko_server_error }

      it "returns Failure with :gateway_error" do
        result = gateway.fetch_price("BTC")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:gateway_error)
      end
    end

    context "when connection times out" do
      before do
        stub_request(:get, %r{api\.coingecko\.com/api/v3/simple/price})
          .to_timeout
      end

      it "returns Failure with :gateway_error" do
        result = gateway.fetch_price("BTC")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:gateway_error)
      end
    end
  end

  describe "#fetch_bulk_prices" do
    context "when CoinGecko returns data for multiple coins" do
      before { stub_coingecko_prices }

      it "returns Success with array of price data" do
        result = gateway.fetch_bulk_prices(%w[BTC ETH])

        expect(result).to be_success
        data = result.value!
        expect(data.size).to eq(2)
        expect(data.pluck(:symbol)).to contain_exactly("BTC", "ETH")
      end
    end

    # F3.5: a known coin answered without a price has no price, not a price of 0.
    context "when a known coin comes back without a price" do
      before do
        stub_request(:get, %r{api\.coingecko\.com/api/v3/simple/price})
          .to_return(status: 200, body: { "bitcoin" => {} }.to_json, headers: { "Content-Type" => "application/json" })
      end

      it "leaves it out rather than pricing it at zero" do
        expect(gateway.fetch_bulk_prices(%w[BTC]).value!).to be_empty
      end
    end

    context "when no symbols are recognized" do
      it "returns Success with empty array" do
        result = gateway.fetch_bulk_prices(%w[FAKE1 FAKE2])

        expect(result).to be_success
        expect(result.value!).to be_empty
      end
    end
  end

  describe "#fetch_historical" do
    context "when CoinGecko returns valid market chart" do
      before { stub_coingecko_historical(coin_id: "bitcoin", days: 7) }

      it "returns Success with daily price data" do
        result = gateway.fetch_historical("BTC", 7.days.ago.to_date, Date.current)

        expect(result).to be_success
        bars = result.value!
        expect(bars.size).to eq(7)
        expect(bars.first).to include(:date, :close)
        expect(bars.first[:close]).to be_a(BigDecimal)
      end
    end

    context "when symbol is unknown" do
      it "returns Failure with :not_found" do
        result = gateway.fetch_historical("UNKNOWN_COIN")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:not_found)
      end
    end

    context "when API returns empty data" do
      before { stub_coingecko_historical_empty }

      it "returns Failure with :parse_error" do
        result = gateway.fetch_historical("BTC")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:parse_error)
      end
    end
  end

  it "knows the large coins by their ticker and by the pair the search gives them" do
    ids = %w[XRP xrp-usd LTC-USD UNI UNI7083-USD ARB11841-USD].index_with { |symbol| described_class.coin_id(symbol) }

    expect(ids).to eq("XRP" => "ripple", "xrp-usd" => "ripple", "LTC-USD" => "litecoin", "UNI" => "uniswap", "UNI7083-USD" => "uniswap", "ARB11841-USD" => "arbitrum")
  end

  it "does not price another coin that shares the ticker" do
    expect(%w[ARB-USD UNI-USD PEPE-USD NOSUCH-USD].map { |symbol| described_class.coin_id(symbol) }).to all(be_nil)
  end

  describe "#fetch_market_data" do
    context "when CoinGecko returns valid market data" do
      before { stub_coingecko_markets }

      it "returns Success with extended market fields" do
        result = gateway.fetch_market_data(%w[BTC])

        expect(result).to be_success
        data = result.value!
        expect(data.size).to eq(1)

        btc = data.first
        expect(btc[:symbol]).to eq("BTC")
        expect(btc[:price]).to eq(67_250.0.to_d)
        expect(btc[:circulating_supply]).to eq(19_600_000.to_d)
        expect(btc[:total_supply]).to eq(21_000_000.to_d)
        expect(btc[:max_supply]).to eq(21_000_000.to_d)
        expect(btc[:fully_diluted_valuation]).to eq(1_080_000_000_000.to_d)
        expect(btc[:total_volume]).to eq(28_400_000_000.to_d)
        expect(btc[:ath]).to eq(73_750.0.to_d)
        expect(btc[:ath_change_percentage]).to eq(-8.81.to_d)
        expect(btc[:atl]).to eq(67.81.to_d)
      end
    end

    context "when no symbols are recognized" do
      it "returns Success with empty array" do
        result = gateway.fetch_market_data(%w[FAKE1 FAKE2])

        expect(result).to be_success
        expect(result.value!).to be_empty
      end
    end

    context "when rate limited (429)" do
      before { stub_coingecko_markets_rate_limited }

      it "returns Failure with :rate_limited" do
        result = gateway.fetch_market_data(%w[BTC])

        expect(result).to be_failure
        expect(result.failure.first).to eq(:rate_limited)
      end
    end
  end

  describe "API key resolution" do
    context "when Integration record exists with valid key" do
      before do
        create(:integration, provider_name: "CoinGecko", api_key_encrypted: "db_key")
      end

      it "uses the database key" do
        expect { described_class.new }.not_to raise_error
      end
    end

    context "when no Integration record exists" do
      it "raises ApiKeyNotConfiguredError" do
        expect { described_class.new }.to raise_error(
          MarketData::Gateways::ApiKeyNotConfiguredError, /CoinGecko/
        )
      end
    end

    context "when Integration exists but api_key_encrypted is nil" do
      before { create(:integration, :keyless, provider_name: "CoinGecko") }

      it "raises ApiKeyNotConfiguredError" do
        expect { described_class.new }.to raise_error(
          MarketData::Gateways::ApiKeyNotConfiguredError
        )
      end
    end
  end

  describe "pro tier resolution" do
    context "when Integration has pro_tier setting" do
      before do
        create(:integration, provider_name: "CoinGecko",
               api_key_encrypted: "db_key",
               settings: { "pro_tier" => true })
      end

      it "uses pro API base URL" do
        gw = described_class.new
        expect(gw.send(:instance_variable_get, :@pro)).to be true
      end
    end

    context "when Integration has no pro_tier setting" do
      before do
        create(:integration, provider_name: "CoinGecko",
               api_key_encrypted: "db_key",
               settings: {})
      end

      it "defaults to demo tier" do
        gw = described_class.new
        expect(gw.send(:instance_variable_get, :@pro)).to be false
      end
    end
  end
  # The audit asked for MXN here. Measured 2026-08-26, CoinGecko does not quote
  # MXN — it computes it: the implied rate was identical across coins (16.9454)
  # and 0.11% off Banxico's FIX. Asking for it would move the FX hop somewhere
  # unauditable and relabel every stored row, since asset_price_histories has no
  # currency column of its own.
  it "quotes against USD, and every request says so" do
    stub_coingecko_prices

    gateway.fetch_bulk_prices([ "BTC" ])

    expect(described_class::QUOTE_CURRENCY).to eq("usd")
    expect(a_request(:get, %r{api\.coingecko\.com/api/v3/simple/price})
      .with(query: hash_including("vs_currencies" => "usd"))).to have_been_made
  end
end
