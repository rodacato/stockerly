require "rails_helper"

# D11. What a headless browser can prove: the route is real, the frame loads,
# the dialog opens and closes, the total recalculates, and the FX field fills
# with the rate for the date entered. What it cannot prove is the reason the
# sticky footer exists — an iOS keyboard covering a bottom-anchored sheet does
# not reproduce here. That acceptance is the `Con teclado` artboard on a phone.
RSpec.describe "Registrar movimiento", type: :system, js: true do
  let!(:user) { create(:user, email: "sheet@test.com", password: "password123", onboarded_at: Time.current, preferred_currency: "MXN") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "AAPL", name: "Apple", currency: "USD", current_price: 180) }

  before do
    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 5, 12), rate: 17.0, source: "banxico_fix")
    visit login_path
    fill_in "Correo electrónico", with: "sheet@test.com"
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
    visit market_asset_numbers_path("AAPL")
  end

  it "opens the sheet over the page" do
    click_link "Registrar movimiento"

    expect(page).to have_css("dialog[open]")
    expect(page).to have_field("trade[asset_symbol]")
    expect(page).to have_current_path(new_trade_path(symbol: "AAPL"))
  end

  it "closes on the X and forgets what was typed" do
    click_link "Registrar movimiento"
    fill_in "trade[shares]", with: "7"
    find("button[aria-label='Cerrar']").click

    expect(page).to have_no_css("dialog[open]")

    click_link "Registrar movimiento"
    expect(page).to have_field("trade[shares]", with: "")
  end

  it "keeps the total in view while the fields are filled" do
    click_link "Registrar movimiento"
    fill_in "trade[shares]", with: "10"
    fill_in "trade[price_per_share]", with: "150"

    expect(page).to have_css("[data-trade-sheet-target='total']", text: "MXN 1,500.00")
  end

  it "fills the FX rate with the fix of the date entered, not of today" do
    click_link "Registrar movimiento"
    select "USD", from: "trade[currency]"
    fill_in "trade[executed_at]", with: "2026-05-12"

    expect(page).to have_field("trade[fx_rate_at_execution]", with: "17")
  end

  it "asks again for the shares to close when the day is before a split" do
    SplitAdjustment.create!(asset: asset, ex_date: Date.new(2026, 5, 10), ratio_from: 1, ratio_to: 10)
    visit new_trade_path(side: "sell", symbol: "AAPL", shares: "100")
    expect(page).to have_field("trade[shares]", with: "100")

    fill_in "trade[executed_at]", with: "2026-05-09"
    expect(page).to have_field("trade[shares]", with: "")

    fill_in "trade[executed_at]", with: "2026-05-20"
    expect(page).to have_field("trade[shares]", with: "100")
  end

  it "asks for the maturity only when buying fixed income" do
    create(:asset, :fixed_income, symbol: "CETES_28D", name: "CETES 28 días")
    click_link "Registrar movimiento"

    fill_in "trade[asset_symbol]", with: "AAPL"
    expect(page).to have_no_field("trade[maturity_date]")

    fill_in "trade[asset_symbol]", with: "cetes_28d"
    expect(page).to have_field("trade[maturity_date]")

    find("label", text: "Venta").click
    expect(page).to have_no_field("trade[maturity_date]")
  end

  # A modal <dialog> sits in the top layer, where no z-index reaches: the toast
  # only shows above it from inside the top layer too.
  it "shows a refused save above the sheet that stays open" do
    click_link "Registrar movimiento"
    find("label", text: "Venta").click
    fill_in "trade[asset_symbol]", with: "AAPL"
    select "MXN", from: "trade[currency]"
    fill_in "trade[shares]", with: "10"
    fill_in "trade[price_per_share]", with: "150"
    click_button "Guardar movimiento"

    expect(page).to have_css("#flash_messages:popover-open", text: "No tenías suficientes títulos en esa fecha para esa venta.")
    expect(page).to have_css("dialog[open]")
  end

  it "hides the FX field when there is nothing to convert" do
    click_link "Registrar movimiento"
    select "MXN", from: "trade[currency]"

    expect(page).to have_no_css("[data-trade-sheet-target='fxCard']", visible: :visible)
  end

  context "when he reads his money in dollars" do
    let!(:user) { create(:user, email: "sheet@test.com", password: "password123", onboarded_at: Time.current, preferred_currency: "USD") }

    before do
      click_link "Registrar movimiento"
      select "MXN", from: "trade[currency]"
      fill_in "trade[shares]", with: "10"
      fill_in "trade[price_per_share]", with: "170"
    end

    it "converts the total of a trade in pesos" do
      fill_in "trade[executed_at]", with: "2026-05-12"

      expect(page).to have_css("[data-trade-sheet-target='total']", text: "USD 100.00")
    end

    it "leaves it in pesos when that day has no rate" do
      fill_in "trade[executed_at]", with: "2020-05-12"

      expect(page).to have_css("[data-trade-sheet-target='total']", text: "MXN 1,700.00")
    end
  end
end
