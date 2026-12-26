require "rails_helper"

RSpec.describe "Uploading a Bitso statement", type: :request do
  let(:user) { create(:user, preferred_currency: "USD", onboarded_at: Time.current) }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:vt) { create(:asset, :etf, symbol: "VT", currency: "USD") }
  let(:header) { "Jane Example    Monthly Statement     Period: OCTOBER - 2026   Account No: 000000000" }
  let(:entries) do
    [ "10/05/2026   Trade Entry   buy    VT      0.500000000   $150.00   -$75.00    $ --",
      "10/05/2026   Trade Entry   buy    VT      0.500000000   $150.00   -$75.00    $ --",
      "10/19/2026   Trade Entry   sell   VT      0.250000000   $160.00   $40.00     $0.10" ]
  end

  before do
    [ 5, 19 ].each { |day| FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, day), rate: 18) }
    login_as(user)
  end

  def reads(lines) = allow(PythonRunner).to receive(:call).with("pdf_text.py", input: a_string_starting_with("%PDF-")).and_return(Dry::Monads::Success("pages" => [ [ header, *lines ].join("\n") ]))
  def preview = post(preview_trade_import_path, params: { archivo: fixture_file_upload("bitso_statement.pdf", "application/pdf") })
  def carried = response.parsed_body.at_css("[name=contenido]")&.then { |field| field["value"] || field.text }.to_s
  def upload = preview.then { post trade_imports_path, params: { contenido: carried } }

  it "previews its trades, imports them on confirm and keeps nothing personal" do
    reads(entries)

    expect { preview }.not_to change(Trade, :count)
    expect(response.body).not_to include("Jane Example", "000000000 ")
    expect(response.body).to include("Encontré 2 compras y 1 venta", "Venta del 19 oct 2026: 0.25 a 160 USD")
    expect(carried.lines.size).to eq(4)

    post trade_imports_path, params: { contenido: carried }
    expect(portfolio.trades.count).to eq(3)
    expect(portfolio.positions.sole.shares).to eq(0.75)
    expect(portfolio.trades.sells.sole).to have_attributes(price_per_share: 160, fee: 0.1, executed_at: Date.new(2026, 10, 19).beginning_of_day)
  end

  it "adds nothing the second time" do
    reads(entries)
    upload

    expect { preview }.not_to change(Trade, :count)
    expect(response.body).to include("Ya tenías todo lo que trae este archivo")
  end

  it "warns when a pasted row with no id equals a saved trade, and when nothing was chosen" do
    csv = "asset_symbol,side,shares,price_per_share,currency,executed_at\nVT,buy,0.5,150,USD,2026-10-05"
    post trade_imports_path, params: { contenido: csv }
    post preview_trade_import_path, params: { contenido: csv }
    expect(response.body).to include("1 se parece a una que ya tienes")

    post preview_trade_import_path, params: { contenido: "" }
    expect(response.body).to include("Elige un archivo primero")
  end

  it "recognises a trade saved from another file, once per line, even after a split" do
    position = create(:position, portfolio: portfolio, asset: vt, shares: 5, avg_cost: 15)
    create(:trade, portfolio: portfolio, asset: vt, position: position, side: :buy, shares: 5, price_per_share: 15, currency: "USD", external_id: "order-9", executed_at: Time.utc(2026, 10, 5, 15))
    SplitAdjustment.create!(asset: vt, ex_date: Date.new(2026, 11, 2), ratio_from: 1, ratio_to: 10)
    reads(entries.first(2))
    upload

    expect(portfolio.trades.count).to eq(2)
    expect(portfolio.trades.order(:id).last).to have_attributes(shares: 5, price_per_share: 15)
    expect(position.reload.shares).to eq(10)
  end

  it "refuses the whole file when one trade cannot be read, or its amount does not add up" do
    [ "10/20/2026   Trade Entry   buy    VT      ???   $150.00   -$75.00    $ --",
      "10/20/2026   Trade Entry   buy    VT      0.500000000   $150.00   -$95.00    $ --" ].each do |broken|
      reads(entries + [ broken ])
      preview

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("no tomé nada")
    end
  end

  it "says what it does not recognise, what brings no trades, and what it cannot open" do
    reads([])
    preview
    expect(response.body).to include("no trae compras ni ventas")

    allow(PythonRunner).to receive(:call).and_return(Dry::Monads::Success("pages" => [ "Factura de luz" ]))
    preview
    expect(response.body).to include("No reconozco este PDF")

    { locked: "pide contraseña", timeout: "Tardé demasiado", unreadable: "no tomé nada", gateway_error: "No pude leer el PDF" }.each do |reason, message|
      allow(PythonRunner).to receive(:call).and_return(Dry::Monads::Failure([ reason, "" ]))
      preview
      expect(response.body).to include(message)
    end
  end

  it "reads the PDF itself", :real_subprocess do
    skip "pypdf is not installed here" unless PythonRunner.call("probe.py").value_or({})["pypdf"]
    upload

    expect(portfolio.trades.count).to eq(3)
  end
end
