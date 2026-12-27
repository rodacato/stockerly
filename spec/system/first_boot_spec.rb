require "rails_helper"

RSpec.describe "First boot", type: :system, js: true, setup_bypass: false do
  before { load Rails.root.join("config/initializers/event_subscriptions.rb") }

  it "takes a new owner from nothing to Hoy with one asset and no key" do
    visit root_path
    fill_in "Nombre", with: "Ana"
    fill_in "Correo electrónico", with: "ana@test.com"
    fill_in "Contraseña", with: "password123", match: :first
    fill_in I18n.t("auth.reset.confirmar"), with: "password123"
    click_button "Crear cuenta y continuar"

    find("summary", text: "Anotar una compra a mano").click
    select "Apple Inc. (AAPL)", from: "¿Cuál tienes?"
    fill_in "¿Cuántas?", with: "2"
    fill_in "¿A qué precio?", with: "180"
    click_button "Anotarla"

    expect(page).to have_css("h1", text: "¿Cómo te aviso?")
    click_link "Seguir"
    click_button "Ahora no, ir a Hoy"

    expect(page).to have_current_path(dashboard_path)
    expect(page).to have_content("Estoy trayendo tus precios")
    expect(page).to have_content("Apple Inc.")
    expect(Integration.where.not(api_key_encrypted: nil)).to be_empty
  end
end
