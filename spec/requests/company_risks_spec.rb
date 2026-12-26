require "rails_helper"

RSpec.describe "Qué puede salir mal", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, :admin, onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let!(:asset) { create(:asset, symbol: "ACME", name: "Acme", currency: "USD", current_price: 100, price_updated_at: Time.current) }
  let(:annual) { "We depend on a single supplier for our most important part." }
  let(:quarterly) { "Our chief executive announced that she will leave the company." }

  before do
    create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 90, status: :open)
    EventBus.subscribe(MarketData::Events::ReportsFiled, Assistant::Handlers::ReadRisks)
    EventBus.subscribe(Assistant::Events::RisksRead, MarketData::Handlers::StoreRisks)
    login_as(user)
  end

  def contact = SiteConfig.set("sec_contact_email", "contacto@example.test")
  def section = response.parsed_body.at_css("section[aria-labelledby=riesgos]")
  def shown(symbol = "ACME") = get(market_asset_path(symbol)).then { section.text.squish }

  def connect(sharing: true)
    Integration.create!(provider_name: "Asistente", provider_type: "Assistant", connection_status: :connected, api_key_encrypted: "sk-test",
                        settings: { "base_url" => "https://api.anthropic.com", "model" => "m", "read_holdings" => sharing })
  end

  def files(*reports)
    headers = { "User-Agent" => "Stockerly contacto@example.test" }
    stub_request(:get, "https://www.sec.gov/files/company_tickers.json").with(headers: headers).to_return(body: { "0" => { cik_str: 42, ticker: "ACME" } }.to_json)
    rows = reports.map { |form, accession, on, _| [ form, accession, on, "r.htm" ] }.transpose
    stub_request(:get, "https://data.sec.gov/submissions/CIK0000000042.json").with(headers: headers)
      .to_return(body: { filings: { recent: %w[form accessionNumber filingDate primaryDocument].zip(rows).to_h } }.to_json)
    reports.each do |_, accession, _, text|
      stub_request(:get, "https://www.sec.gov/Archives/edgar/data/42/#{accession.delete("-")}/r.htm").with(headers: headers)
        .to_return(body: "<p>Item 1A. Risk Factors</p><p>#{text}</p><p>Item 2. Properties</p>")
    end
  end

  def answers(*rows)
    text = rows.map { |title, quote| { titulo: title, explicacion: "Eso cambiaría su negocio.", cita: quote } }.to_json
    stub_request(:post, "https://api.anthropic.com/v1/messages")
      .to_return(headers: { "Content-Type" => "text/event-stream" }, body: "event: content_block_delta\ndata: #{ { type: "content_block_delta", delta: { type: "text_delta", text: text } }.to_json }\n\n")
  end

  def sync
    allow_any_instance_of(MarketData::Gateways::SecEdgarGateway).to receive(:sleep)
    perform_enqueued_jobs { SyncCompanyReportsJob.perform_now }
  end

  include ActiveJob::TestHelper

  it "shows each risk with its report, says what is new, and lets him use one as his reason to leave" do
    contact
    connect
    files([ "10-Q", "42-26-2", "2026-11-05", quarterly ], [ "10-K", "42-26-1", "2026-02-10", annual ], [ "10-K", "42-25-1", "2025-02-10", "old" ])
    answers([ "Falla su proveedor", annual ], [ "Se va su directora", quarterly ], [ "Inventado", "This sentence is nowhere in any of the reports filed." ])
    sync

    expect(shown).to include("Riesgo nuevo: Se va su directora", "Reporte trimestral de la empresa, en inglés, 5 nov 2026", "Falla su proveedor", annual, "Reporte anual de la empresa, en inglés, 10 feb 2026")
    expect(shown).not_to include("Inventado", "Riesgo nuevo: Falla")
    expect(section.css("a[href*='sec.gov']").pluck("rel")).to all(eq("noopener noreferrer"))

    get section.at_css("a[href*='decidir=keep']")["href"]
    expect(response.parsed_body.at_css("[name=exit_note]").text.strip).to eq("Se va su directora")
  end

  it "reads each report once, and gives up on a model that never answers well" do
    contact
    connect
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    model = answers([ "Inventado", "This sentence is nowhere in any of the reports filed." ])
    5.times { sync }
    expect(model).to have_been_requested.times(3)
    expect(shown).to include("Encontré el reporte de la empresa, pero todavía no lo resumo")

    files([ "10-Q", "42-26-2", "2026-11-05", quarterly ], [ "10-K", "42-26-1", "2026-02-10", annual ])
    WebMock.reset_executed_requests!
    answers([ "Se va su directora", quarterly ])
    2.times { sync }
    expect(a_request(:post, "https://api.anthropic.com/v1/messages")).to have_been_made.once
    expect(shown).to include("Riesgo nuevo: Se va su directora")
  end

  it "counts a failed answer as a try, so a model that is cut off is not paid every morning" do
    contact
    connect
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    cut = { type: "message_delta", delta: { stop_reason: "max_tokens" } }.to_json
    model = stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(headers: { "Content-Type" => "text/event-stream" }, body: "data: #{cut}\n\n")
    5.times { sync }
    expect(model).to have_been_requested.times(3)
  end

  it "does not use up the tries on a provider that refused, which charges nothing" do
    contact
    connect
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(status: 401, body: "{}")
    4.times { sync }
    answers([ "Falla su proveedor", annual ])
    sync
    expect(shown).to include("Falla su proveedor")
  end

  it "counts a try when the answer breaks off midway, but not when nobody answered" do
    gateway = Assistant::Gateways::AnthropicMessages.new(base_url: "https://api.anthropic.com", api_key: "k", model: "m")
    ask = -> { gateway.stream(system: "s", messages: []) { |text| text } }
    stub_request(:post, "https://api.anthropic.com/v1/messages").to_raise(Errno::ECONNREFUSED)
    expect(&ask).to raise_error(Assistant::Gateways::AnthropicMessages::Refused)
    stub_request(:post, "https://api.anthropic.com/v1/messages").to_raise(EOFError)
    expect(&ask).to raise_error(an_instance_of(Assistant::Gateways::AnthropicMessages::Error))
  end

  it "asks for a few readings per run, however many reports are waiting" do
    waiting = Array.new(7) do |i|
      create(:asset, symbol: "W#{i}", currency: "USD").tap do |held|
        held.company_reports.create!(form: "10-K", accession: "1", url: "https://www.sec.gov/x", filed_on: Date.new(2026, 2, 10), risk_text: "One supplier.")
        ReportCheck.create!(asset: held)
      end
    end
    asked = []
    allow(EventBus).to receive(:publish) { |event| asked << event.asset_id }
    expect(MarketData::UseCases::RequestRiskReadings.call(assets: waiting)).to eq(5)
    travel_to(1.day.from_now) { MarketData::UseCases::RequestRiskReadings.call(assets: waiting) }
    expect(asked.uniq).to match_array(waiting.map(&:id))

    CompanyReport.update_all(risk_text: "")
    expect(MarketData::UseCases::RequestRiskReadings.call(assets: waiting)).to eq(0)
  end

  it "says so when what would make him leave is too long" do
    contact
    post market_asset_decisions_path("ACME"), params: { kind: "keep", reason: "Crece", exit_note: "x" * 501 }
    expect(response.parsed_body.at_css("#exit_note_error").text).to include("muy largo")
    post market_asset_decisions_path("ACME"), params: { kind: "keep", reason: "Crece", exit_note: "x\r\n" * 250 }
    expect(portfolio.decisions.sole.exit_note.size).to eq(499)
  end

  it "says a newer report is not summarised yet, over the risks it already had" do
    contact
    connect
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    answers([ "Falla su proveedor", annual ])
    sync
    expect(shown).not_to include("Hay un reporte más nuevo")
    Integration.sole.update!(settings: Integration.sole.settings.merge("read_holdings" => false))
    files([ "10-Q", "42-26-2", "2026-11-05", quarterly ], [ "10-K", "42-26-1", "2026-02-10", annual ])
    sync
    expect(shown).to include("Falla su proveedor", "Hay un reporte más nuevo que todavía no resumo. Reporte trimestral de la empresa, en inglés, 5 nov 2026")
  end

  it "reads what it could download when another report fails" do
    contact
    connect
    files([ "10-Q", "42-26-2", "2026-11-05", quarterly ], [ "10-K", "42-26-1", "2026-02-10", annual ])
    stub_request(:get, "https://www.sec.gov/Archives/edgar/data/42/42261/r.htm").to_return(status: 500)
    answers([ "Se va su directora", quarterly ])
    sync
    expect(shown).to include("Se va su directora")
    expect(SystemLog.last).to be_error
  end

  it "does not promise reports that will never come" do
    contact
    files([ "20-F", "42-26-1", "2026-02-10", annual ])
    sync
    expect(shown).to include("no entrega el reporte anual que se usa en Estados Unidos")

    create(:asset, symbol: "AJENA", currency: "USD")
    expect(shown("AJENA")).to include("esta no la tienes")
  end

  it "adds the risk to what he had written, never in its place" do
    contact
    portfolio.decisions.create!(asset: asset, kind: :keep, reason: "Crece", exit_note: "si baja sus ventas", price: 100)
    report = asset.company_reports.create!(form: "10-K", accession: "1", url: "https://www.sec.gov/x", filed_on: Date.new(2026, 2, 10))
    report.risks.create!(title: "Falla su proveedor", summary: "Depende de uno solo.", quote: annual)
    shown
    get section.at_css("a[href*='decidir=keep']")["href"]
    expect(response.parsed_body.at_css("[name=exit_note]").text.strip).to eq("si baja sus ventas; Falla su proveedor")
  end

  it "sends nothing to the model while he does not share what he holds, and links the report" do
    contact
    connect(sharing: false)
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    sync

    expect(a_request(:post, "https://api.anthropic.com/v1/messages")).not_to have_been_made
    expect(shown).to include("falta dejar que el asistente lea", "Reporte anual de la empresa, en inglés, 10 feb 2026")
  end

  it "asks the SEC nothing without a contact, and says where to give one" do
    sync
    expect(a_request(:any, /sec\.gov/)).not_to have_been_made
    expect(shown).to include("me falta un correo de contacto")

    patch admin_reports_contact_path, params: { sec_contact_email: "no es correo" }
    expect(MarketData::Gateways::SecEdgarGateway.contact).to be_nil
    patch admin_reports_contact_path, params: { sec_contact_email: "contacto@example.test" }
    expect(MarketData::Gateways::SecEdgarGateway.contact).to eq("contacto@example.test")
    expect(SiteConfigChange.count).to eq(0)
    expect(shown).to include("Todavía no leo sus reportes")
    patch admin_reports_contact_path, params: { sec_contact_email: "" }
    expect(MarketData::Gateways::SecEdgarGateway.contact).to be_nil
  end

  it "keeps the last sheet when the SEC does not answer, and says since when" do
    contact
    connect
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    answers([ "Falla su proveedor", annual ])
    sync
    stub_request(:get, "https://www.sec.gov/files/company_tickers.json").to_return(status: 503)

    travel_to(8.days.from_now) do
      login_as(user)
      sync
      expect(shown).to include("Falla su proveedor", "No he podido buscar reportes nuevos desde el")
    end
    expect(SystemLog.last).to be_error
  end

  it "says why there is none for a fund or a company that files elsewhere, and lists crypto's own" do
    contact
    create(:asset, :etf, symbol: "VT", currency: "USD")
    create(:asset, symbol: "WALMEX", currency: "MXN")
    create(:asset, symbol: "BTC", name: "Bitcoin", asset_type: :crypto, currency: "USD")
    files([ "10-K", "42-26-1", "2026-02-10", annual ])
    asset.update!(symbol: "OTRA")
    sync

    expect(shown("VT")).to include("Un fondo reparte tu dinero")
    expect([ shown("WALMEX"), shown("OTRA") ]).to all(include("no entrega el reporte anual que se usa"))
    expect(shown("BTC")).to include("Su precio se desploma", "Ley Fintech, artículo 34, 9 mar 2018", "Boletín de la SEC sobre custodia, en inglés, 12 dic 2025")
  end
end
