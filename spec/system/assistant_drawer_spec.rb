require "rails_helper"

# #872's Definition of done, in a browser: from an asset's page, Velita opens
# the drawer, a suggestion is asked, the cards land at once and the prose
# streams into the same drawer. The provider is the one boundary stubbed.
RSpec.describe "Velita's drawer", type: :system, js: true do
  include ActiveJob::TestHelper

  let!(:user) { create(:user, email: "velita@test.com", password: "password123", onboarded_at: Time.current) }
  let!(:asset) { create(:asset, symbol: "NVDA", name: "NVIDIA", current_price: 110, price_updated_at: Time.current) }

  # The suite's cable adapter keeps broadcasts in memory; the browser needs
  # them delivered, as Solid Cable does in production.
  around do |example|
    original = ActionCable.server.pubsub
    ActionCable.server.instance_variable_set(:@pubsub, ActionCable::SubscriptionAdapter::Async.new(ActionCable.server))
    example.run
  ensure
    ActionCable.server.instance_variable_set(:@pubsub, original)
  end

  before do
    create(:technical_reading, asset: asset, readings: { "close" => 110.0, "rsi" => 72.4 })
    Integration.create!(provider_name: "Asistente", provider_type: "Assistant", connection_status: :connected, api_key_encrypted: "sk-test",
                        settings: { "base_url" => "https://api.anthropic.com", "model" => "claude-haiku-5-5", "show_velita" => true })
    stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(
      status: 200, headers: { "Content-Type" => "text/event-stream" },
      body: %(event: content_block_delta\ndata: #{ { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "El RSI de NVDA está en 72.4 [2]." } }.to_json }\n\n)
    )

    page.current_window.resize_to(1280, 900)
    visit login_path
    fill_in "Correo electrónico", with: "velita@test.com"
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
  end

  def open_velita = find("a[aria-label='#{I18n.t("assistant.launcher.abrir")}']").click

  it "opens from the tab on a phone, about the asset on screen, with nothing floating over the page" do
    page.current_window.resize_to(390, 844)
    visit market_asset_path("NVDA")
    expect(page).to have_no_css("a[aria-label='#{I18n.t("assistant.launcher.abrir")}']")

    within("nav[aria-label='#{I18n.t("nav.principal")}']") { click_link "Platícalo" }

    expect(page).to have_css("input[name='question[symbol]'][value='NVDA']", visible: :all)
    expect(page).to have_no_css("dialog.assistant-sheet[open]")
  end

  it "answers a suggestion about the asset inside the drawer" do
    visit market_asset_numbers_path("NVDA")
    open_velita

    expect(page).to have_css("dialog.assistant-sheet[open]")
    expect(page).to have_text(I18n.t("assistant.questions.new.sobre", symbol: "NVDA", posiciones: I18n.t("assistant.questions.new.no_ve_tus_posiciones")))
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    expect(page).to have_no_text(I18n.t("assistant.questions.new.no_es_recomendacion"))

    click_button I18n.t("assistant.questions.new.sugerencias.activo.rsi", symbol: "NVDA")

    within("dialog.assistant-sheet") do
      expect(page).to have_text(I18n.t("assistant.questions.answer.buscando"))
      expect(page).to have_no_css("#assistant_suggestions")
    end

    perform_enqueued_jobs

    within("dialog.assistant-sheet") do
      expect(page).to have_text("El RSI de NVDA está en 72.4 [2].")
      expect(page).to have_text(I18n.t("assistant.questions.new.no_es_recomendacion"))
      expect(page).to have_css("summary", text: "RSI (14) · NVDA")
      expect(page).to have_no_css("section[id$='_2']", text: "72.4")

      click_link "[2]"

      expect(page).to have_css("section[id$='_2']", text: "72.4")
    end
  end

  it "reopens an earlier conversation from its history" do
    AssistantConversation.create!(token: "ayer", screen: "panorama")
                         .messages.create!(question: "¿Qué es el VIX?", status: :answered, answer: "Mide la volatilidad.", created_at: 1.day.ago)
    visit dashboard_path
    open_velita

    within("dialog.assistant-sheet") do
      find("a[aria-label='#{I18n.t("assistant.sheet_header.anteriores")}']").click
      click_link "¿Qué es el VIX?"

      expect(page).to have_text("Mide la volatilidad.")
      expect(page).to have_css("input[name='question[token]'][value='ayer']", visible: :all)
    end
  end

  it "leaves the page usable on a desktop, as a side panel" do
    page.current_window.resize_to(1280, 900)
    visit dashboard_path
    open_velita

    expect(page).to have_css("dialog.assistant-sheet[open]")
    expect(page.evaluate_script("document.querySelector('dialog.assistant-sheet').matches(':modal')")).to be(false)
  end

  it "closes the desktop panel on Esc, which a non-modal dialog does not do by itself" do
    page.current_window.resize_to(1280, 900)
    visit dashboard_path
    open_velita
    expect(page).to have_css("dialog.assistant-sheet[open]")

    find("dialog.assistant-sheet").send_keys(:escape)

    expect(page).to have_no_css("dialog.assistant-sheet[open]")
  end

  it "leaves the drawer for Ajustes when the connection dropped while it was open" do
    visit market_asset_numbers_path("NVDA")
    open_velita
    expect(page).to have_css("dialog.assistant-sheet[open]")
    Integration.find_by(provider_name: "Asistente").update!(connection_status: :disconnected)

    click_button I18n.t("assistant.questions.new.sugerencias.activo.rsi", symbol: "NVDA")

    expect(page).to have_current_path(settings_assistant_path)
    expect(page).to have_text(I18n.t("assistant.questions.create.sin_conexion"))
  end

  it "closes on its X and takes the URL back with it" do
    visit dashboard_path
    open_velita
    expect(page).to have_current_path(%r{\A/assistant\?from=panorama})

    find("button[aria-label='#{I18n.t("assistant.questions.new.cerrar")}']").click

    expect(page).to have_no_css("dialog.assistant-sheet[open]")
    expect(page).to have_current_path(dashboard_path)
  end

  it "keeps the finished answer when the cards sent before it arrive after it" do
    conversation = AssistantConversation.create!(token: "t1")
    message = conversation.messages.create!(question: "¿Y el RSI?", status: :pending)
    draw = ->(partial) { ApplicationController.render(partial: "assistant/questions/#{partial}", locals: { message: message }) }
    message.update!(status: :streaming, cards: [])
    cards = draw.("message")
    message.update!(status: :answered, answer: "Va en 72.4.")
    answer = draw.("answer")

    visit assistant_path(c: conversation.token)
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    page.execute_script("document.getElementById('assistant_answer_#{message.id}').dataset.renderedAt = 0")
    { "answer" => answer, "message" => cards }.each do |part, html|
      page.execute_script("Turbo.renderStreamMessage(arguments[0])", %(<turbo-stream action="replace" target="assistant_#{part}_#{message.id}"><template>#{html}</template></turbo-stream>))
    end

    expect(page).to have_css("#assistant_message_#{message.id}", text: "Va en 72.4.")
    expect(page).to have_no_text(I18n.t("assistant.questions.answer.escribiendo"))
  end
end
