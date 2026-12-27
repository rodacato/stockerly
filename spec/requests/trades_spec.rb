require "rails_helper"

RSpec.describe "Trades", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:user) { create(:user, email: "trader@example.com", password: "password123") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "AAPL") }

  let(:valid_buy_params) do
    { trade: { asset_symbol: "AAPL", side: "buy", shares: "10", price_per_share: "150.0" } }
  end

  it "proposes the day in Mexico, also in the evening" do
    travel_to(Time.utc(2026, 12, 27, 1)) do
      login_as(user)
      get new_trade_path

      expect(response.parsed_body.at_css("[name='trade[executed_at]']")["value"]).to eq("2026-12-26")
    end
  end

  describe "POST /trades" do
    before { login_as(user) }

    it "creates a buy trade and redirects with notice" do
      expect {
        post trades_path, params: valid_buy_params
      }.to change(Trade, :count).by(1)

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include("Compra registrada")
    end

    it "creates a sell trade when position has enough shares" do
      create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 140.0, status: :open)

      expect {
        post trades_path, params: { trade: { asset_symbol: "AAPL", side: "sell", shares: "5", price_per_share: "160.0" } }
      }.to change(Trade, :count).by(1)

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
    end

    it "opens a fixed-income lot with the maturity the sheet sent" do
      create(:asset, :fixed_income, symbol: "CETES_28D")
      maturity = 28.days.from_now.to_date

      post trades_path, params: { trade: { asset_symbol: "CETES_28D", side: "buy", shares: "100",
                                           price_per_share: "9.85", currency: "MXN", maturity_date: maturity.iso8601 } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(portfolio.positions.last.maturity_date).to eq(maturity)
    end

    it "redirects with alert on invalid params" do
      post trades_path, params: { trade: { asset_symbol: "", side: "buy", shares: "0", price_per_share: "0" } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include("alert")
    end

    it "redirects with alert on insufficient shares" do
      post trades_path, params: { trade: { asset_symbol: "AAPL", side: "sell", shares: "5", price_per_share: "150.0" } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(flash[:alert]).to eq(I18n.t("trades.errores.titulos_insuficientes"))
    end

    it "says that a trade from before a split was converted" do
      Trading::Domain::SplitAdjuster.new(asset_id: Asset.find_by(symbol: "AAPL").id, ex_date: Date.new(2026, 5, 10), ratio_from: 1, ratio_to: 10).adjust!

      post trades_path, params: { trade: { asset_symbol: "AAPL", side: "buy", shares: "2", price_per_share: "1000", executed_at: "2026-05-09" } }

      expect(flash[:notice]).to include("20.0 títulos de AAPL", "split 1:10")
    end

    # ADR-011: the use case names the refusal, the controller says it in es-MX.
    # Both halves used to reach the reader in English — `Not enough shares to
    # sell`, and `must be greater than 0` from the contract underneath.
    it "states a contract refusal in es-MX too" do
      post trades_path, params: { trade: { asset_symbol: "AAPL", side: "buy", shares: "0", price_per_share: "150.0" } }

      expect(flash[:alert]).to eq(I18n.t("dry_validation.errors.greater_than_zero"))
    end

    # Paying in pesos for a dollar asset needs that day's rate to state the
    # cost; without it nothing is saved and the reader is told why.
    it "refuses a trade whose exchange rate is unknown, saving nothing" do
      expect {
        post trades_path, params: { trade: { asset_symbol: "AAPL", side: "buy", shares: "1", price_per_share: "3000",
                                             currency: "MXN", executed_at: "2026-03-10" } }
      }.not_to change(Trade, :count)

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(flash[:alert]).to eq(I18n.t("trades.errores.tc_faltante", currency: "USD"))
    end

    context "with turbo_stream format" do
      # Success redirects now: the sheet's Guardar targets _top so the page
      # navigates and the dialog closes with it. The stream it used to render
      # prepended to #trade_history, a target no surface that could submit the
      # form ever mounted — /trades and /positions have the tbody but no create
      # form, and the sheet lives on Activos and Mi posición, which have neither.
      it "redirects on success rather than streaming into a target nothing mounts" do
        post trades_path, params: valid_buy_params, as: :turbo_stream

        expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      end

      it "streams a fresh sheet when asked to record another" do
        post trades_path, params: valid_buy_params.merge(and_another: "1"), as: :turbo_stream

        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(response.body).to include("trade_sheet")
        expect(response.body).to include(I18n.t("trades.new.guardado_otro"))
      end

      it "responds with turbo_stream error on failure" do
        post trades_path, params: { trade: { asset_symbol: "", side: "buy", shares: "0", price_per_share: "0" } }, as: :turbo_stream

        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(response.body).to include("flash_messages")
      end
    end
  end

  describe "GET /trades/:id/edit" do
    before { login_as(user) }

    let!(:trade) do
      create(:trade, portfolio: portfolio, asset: asset, side: :buy,
             shares: 10.0, price_per_share: 150.0, total_amount: 1500.0, executed_at: 2.days.ago)
    end

    it "returns turbo_stream with edit form" do
      get edit_trade_path(trade), as: :turbo_stream
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("Guardar")
      expect(response.body).to include("Cancelar")
    end

    it "redirects when trade not found" do
      get edit_trade_path(id: 999999)
      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
    end
  end

  describe "PATCH /trades/:id" do
    before { login_as(user) }

    let!(:position) { create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 150.0, status: :open) }
    let!(:trade) do
      create(:trade, portfolio: portfolio, asset: asset, position: position,
             side: :buy, shares: 10.0, price_per_share: 150.0, total_amount: 1500.0, executed_at: 2.days.ago)
    end

    it "updates trade and redirects with notice" do
      patch trade_path(trade), params: { trade: { shares: "15" } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include("Movimiento actualizado.")
      expect(trade.reload.shares).to eq(15.0)
    end

    it "reloads the page after a correction, so every figure agrees" do
      patch trade_path(trade), params: { trade: { shares: "15" } }, as: :turbo_stream

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(response).to have_http_status(:see_other)
    end

    it "refuses an edit the contract rejects, leaving the trade as it was" do
      patch trade_path(trade), params: { trade: { shares: "0" } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(flash[:alert]).to eq(I18n.t("dry_validation.errors.greater_than_zero"))
      expect(trade.reload.shares).to eq(10.0)
    end

    it "rejects update on old trade" do
      trade.update_columns(executed_at: 31.days.ago, created_at: 31.days.ago)

      patch trade_path(trade), params: { trade: { shares: "15" } }

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include(I18n.t("trades.errores.muy_antiguo_editar", dias: 30))
    end
  end

  describe "DELETE /trades/:id" do
    before { login_as(user) }

    let!(:position) { create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 150.0, status: :open) }
    let!(:trade) do
      create(:trade, portfolio: portfolio, asset: asset, position: position,
             side: :buy, shares: 10.0, price_per_share: 150.0, total_amount: 1500.0, executed_at: 2.days.ago)
    end

    it "soft-deletes the trade and redirects" do
      delete trade_path(trade)

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include("Movimiento borrado")
      expect(trade.reload.discarded?).to be true
    end

    it "reloads the page after a delete, so every figure agrees" do
      delete trade_path(trade), as: :turbo_stream

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      expect(response).to have_http_status(:see_other)
    end

    it "rejects deletion of old trade" do
      trade.update_columns(executed_at: 31.days.ago, created_at: 31.days.ago)

      delete trade_path(trade)

      expect(response).to redirect_to(holdings_path(lista: 1, anchor: "compras"))
      follow_redirect!
      expect(response.body).to include(I18n.t("trades.errores.muy_antiguo_eliminar", dias: 30))
    end
  end
end
