require "rails_helper"

RSpec.describe "A refused decision", type: :system, js: true do
  it "leaves the field with the error in view" do
    user = create(:user, password: "password123", onboarded_at: Time.current)
    portfolio = user.portfolio || create(:portfolio, user: user)
    asset = create(:asset, symbol: "ACME", name: "Acme", currency: "USD", current_price: 100, price_updated_at: Time.current)
    create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 90, status: :open)
    5.times { |i| portfolio.saved_links.create!(asset: asset, url: "https://a.test/#{i}", title: "Nota #{i}", quote: "Una frase larga " * 10) }
    page.current_window.resize_to(390, 700)
    visit login_path
    fill_in "Correo electrónico", with: user.email
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
    expect(page).to have_css("main")
    visit market_asset_path("ACME", decidir: "keep")
    click_button I18n.t("market.show.guardar")

    expect(page).to have_css("#reason_error")
    in_view = "(() => { const r = document.getElementById('reason_error').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight })()"
    Timeout.timeout(3) { sleep 0.1 until page.evaluate_script(in_view) }
    sleep 0.3
    expect(page.evaluate_script(in_view)).to be(true)
  end
end
