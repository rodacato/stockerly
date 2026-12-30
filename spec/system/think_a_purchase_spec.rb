require "rails_helper"

RSpec.describe "Thinking a purchase", type: :system, js: true do
  let(:user) { create(:user, email: "buy@example.test", password: "password123", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  before do
    portfolio.update!(before_buying: { "debt" => "no", "savings" => "yes", "horizon" => "long" })
    create(:position, portfolio: portfolio, asset: create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 150), shares: 2, avg_cost: 180)

    visit login_path
    fill_in "Correo electrónico", with: user.email
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
  end

  it "goes from Hoy to what it changes, and saves it" do
    click_link "Pensar una compra"
    check "Nvidia NVDA"
    click_button "Seguir"
    fill_in "¿Por qué?", with: "Bajó sin noticias"
    fill_in "¿Cuánto, en USD?", with: "300"
    click_button "Ver qué cambia"
    expect(page).to have_text("Tu precio promedio pasaría de 180 a 165 USD.")

    click_button "Guardar"
    expect(page).to have_text("Quedaste en comprar 300 USD")
  end

  it "fits a screen 320 px wide while choosing" do
    expect(page).to have_link("Pensar una compra")
    page.current_window.resize_to(320, 800)
    visit new_purchase_path(elegir: 1)
    expect(page).to have_button(I18n.t("purchases.new.buscar"))

    expect(page.evaluate_script("document.documentElement.scrollWidth")).to eq(320)
  end
end
