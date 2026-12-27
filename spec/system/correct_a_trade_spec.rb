require "rails_helper"

RSpec.describe "Correcting a trade from Compras", type: :system, js: true do
  it "corrects a trade in its place, and deletes it after asking" do
    user = create(:user, password: "password123", onboarded_at: Time.current)
    portfolio = user.portfolio || create(:portfolio, user: user)
    asset = create(:asset, symbol: "AAPL", name: "Apple", current_price: 189)
    position = create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: 150)
    trade = create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10, price_per_share: 150, currency: "USD", executed_at: 2.days.ago)
    visit login_path
    fill_in "Correo electrónico", with: user.email
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
    expect(page).to have_css("main")

    visit holdings_path(lista: 1)
    click_link "Corregir"
    expect(page).to have_css("p:focus", text: "Apple")
    expect(page).to have_content("Ganas 390 USD")
    fill_in "trade[price_per_share]", with: "160"
    click_button "Guardar"
    expect(page).to have_content("a 160 USD")
    expect(page).to have_content("Ganas 290 USD")

    click_link "Borrar"
    expect(page).to have_content("¿Borrar este movimiento?")
    click_button "Sí, borrar"
    expect(page).to have_no_css("#trades li")
    expect(trade.reload).to be_discarded
  end
end
