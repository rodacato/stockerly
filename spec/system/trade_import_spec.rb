require "rails_helper"

# Turbo refuses a 200 response to a form POST, and the preview renders rather
# than redirects. Every request spec passed against that for as long as the
# screen has existed, because a request spec does not run Turbo -- so the
# importer's happy path had never once loaded in a browser.
RSpec.describe "Importar movimientos", type: :system, js: true do
  let!(:user) { create(:user, email: "import@test.com", password: "password123", onboarded_at: Time.current, preferred_currency: "USD") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:vt) { create(:asset, :etf, symbol: "VT", currency: "USD") }

  let(:header) { "asset_symbol,side,shares,price_per_share,executed_at,external_id,currency" }

  before do
    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2025, 12, 1), rate: 18.2293, source: "banxico")
    visit login_path
    fill_in "Correo electrónico", with: "import@test.com"
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
  end

  def paste(csv)
    visit new_trade_import_path
    find("summary", text: "Tengo otro archivo").click
    find("textarea").set(csv)
    click_button "Revisar"
  end

  it "reaches the summary when every symbol is known" do
    paste("#{header}\nVT,buy,2.0,100.0,2025-12-08,order-1,USD")

    expect(page).to have_content("Todavía no guardo nada")
    expect(page).to have_button("Guardar 1 movimiento")
  end

  it "reaches the refusal when a symbol is not" do
    paste("#{header}\nNOPE,buy,1.0,10.0,2025-12-08,order-2,USD")

    expect(page).to have_content("Todavía no puedo guardarlas")
    expect(page).to have_content("NOPE")
  end

  it "says which file was chosen" do
    visit new_trade_import_path
    attach_file "archivo", Rails.root.join("spec/fixtures/files/bitso_statement.pdf"), make_visible: true

    expect(page).to have_content("bitso_statement.pdf")
  end

  it "imports for real from the summary" do
    paste("#{header}\nVT,buy,2.0,100.0,2025-12-08,order-1,USD")
    click_button "Guardar 1 movimiento"

    expect(page).to have_current_path(holdings_path)
    expect(Trade.count).to eq(1)
  end

  it "asks what to do with a purchase typed at another price, on a narrow phone" do
    Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "VT", side: "buy", shares: 2, price_per_share: 105, executed_at: "2025-12-08" })
    page.current_window.resize_to(320, 800)
    paste("#{header}\nVT,buy,2.0,100.0,2025-12-08,order-1,USD")

    click_button "Guardar"
    expect(page).to have_content("Mismo día y cantidad, otro precio")
    expect(page.evaluate_script("document.documentElement.scrollWidth")).to eq(320)

    choose "Corrige la mía con la del archivo."
    click_button "Guardar"
    expect(page).to have_content("Corregí 1 movimiento.")
    expect(Trade.sole.price_per_share).to eq(100)
  end

  # A slow import used to look like a button that did nothing: the upload form
  # opts out of Turbo, so nothing disabled it or changed its label.
  it "tells the user the file is being read while it submits" do
    visit new_trade_import_path

    # Dispatched, not requestSubmit: a synthetic submit event runs the listener
    # without navigating, so the button can be inspected mid-flight.
    form = "document.querySelector(\"form[action='#{preview_trade_import_path}']\")"
    listening = "Boolean(window.Stimulus?.getControllerForElementAndIdentifier(#{form}, 'submitting'))"
    page.document.synchronize { page.evaluate_script(listening) || raise(Capybara::ElementNotFound, "the form is not listening yet") }
    page.execute_script("#{form}.dispatchEvent(new Event('submit'))")

    expect(page).to have_button("Leyendo el archivo…", disabled: true)

    visit new_trade_import_path

    find("summary", text: "Tengo otro archivo").click
    find("textarea").set("#{header}\nVT,buy,2.0,100.0,2025-12-08,order-1,USD")
    click_button "Revisar"

    expect(page).to have_button("Guardar 1 movimiento")
    expect(find("form[action='#{trade_imports_path}']")["data-turbo-submits-with"]).to eq("Guardando…")
  end
end
