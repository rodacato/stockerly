require "rails_helper"

RSpec.describe "The hint under an exit price", type: :system, js: true do
  it "asks for another price only when the one typed would be refused" do
    user = create(:user, password: "password123", onboarded_at: Time.current)
    portfolio = user.portfolio || create(:portfolio, user: user)
    asset = create(:asset, symbol: "ACME", name: "Acme", currency: "USD", current_price: 130, price_updated_at: Time.current)
    create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 100, status: :open)
    visit login_path
    fill_in "Correo electrónico", with: user.email
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
    expect(page).to have_css("main")
    visit market_asset_path("ACME", decidir: "keep")

    fill_in "exit_price", with: "130"
    expect(page).to have_text(I18n.t("market.show.precio_hoy"))

    fill_in "exit_price", with: "125"
    asset.update!(current_price: 125)
    click_button I18n.t("market.show.guardar")
    expect(page).to have_css("#reason_error")
    expect(page).to have_text("ganarías 50 USD")
    expect(page).to have_no_text(I18n.t("market.show.precio_hoy"))

    # The page scrolls to the error and focuses it; a click before that lands beside the button.
    expect(page).to have_css("#reason:focus")
    fill_in "reason", with: "Sus chips"
    click_button I18n.t("market.show.guardar")
    expect(page).to have_no_css("#reason_error")
    expect(portfolio.exit_prices.sole).to have_attributes(side: "below", price: 125, crossed_price: 125)
  end
end
