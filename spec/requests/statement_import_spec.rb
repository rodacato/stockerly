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

  it "never takes the next day's equal purchase for this one" do
    position = create(:position, portfolio: portfolio, asset: vt, shares: 0.5, avg_cost: 150)
    create(:trade, portfolio: portfolio, asset: vt, position: position, side: :buy, shares: 0.5, price_per_share: 150, currency: "USD", external_id: "order-9", executed_at: Time.utc(2026, 10, 6))
    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 6), rate: 18)
    reads([ entries.first, entries.first.sub("10/05", "10/06") ])
    upload

    expect(portfolio.trades.order(:executed_at).pluck(:executed_at).map(&:to_date)).to eq([ Date.new(2026, 10, 5), Date.new(2026, 10, 6) ])
  end

  it "knows a trade typed with the printed price, and one from a later file with its own id" do
    reads([ "10/05/2026   Trade Entry   buy    VT      100.000000000   $150.12   -$15,012.37    $ --" ])
    upload
    csv = "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id\nVT,buy,100,150.1237,USD,2026-10-05,order-9"
    post preview_trade_import_path, params: { contenido: csv }

    expect(response.body).to include("1 se parece a una que ya tienes")
  end

  it "knows the evening trade of a file with hours, and not a different purchase of the same day" do
    reads(entries.first(1))
    upload
    header = "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id"
    post preview_trade_import_path, params: { contenido: "#{header}\nVT,buy,0.5,150,USD,2026-10-06T01:00:00Z,order-9" }
    expect(response.body).to include("1 se parece a una que ya tienes")

    create(:trade, portfolio: portfolio, asset: vt, side: :buy, shares: 1_000_000, price_per_share: 0.001, currency: "USD", executed_at: Time.utc(2026, 10, 5))
    post preview_trade_import_path, params: { contenido: "#{header}\nVT,buy,2000000,0.001,USD,2026-10-05,order-10" }
    expect(response.body).not_to include("se parece a una que ya tienes")
  end

  it "says a trade typed by hand was deleted when its own export brings it back" do
    typed = create(:trade, portfolio: portfolio, asset: vt, side: :buy, shares: 1, price_per_share: 150, currency: "USD", executed_at: Time.utc(2026, 10, 5), discarded_at: 1.hour.ago)
    id = Trading::Domain::TradeIdentity.of(typed)
    post preview_trade_import_path, params: { contenido: "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id\nVT,buy,1,150,USD,2026-10-05,#{id}\nVT,buy,1,150,USD,2026-10-05,other" }

    expect(response.body.scan("Ya la habías borrado").size).to eq(1)
  end

  it "reads a retired ticker as the asset it became, splits included" do
    create(:asset, symbol: "ECHO", former_symbols: [ "SATS" ]).then { |echo| SplitAdjustment.create!(asset: echo, ex_date: Date.new(2026, 11, 2), ratio_from: 1, ratio_to: 10) }
    reads([ entries.first.sub("VT  ", "SATS") ])
    upload

    expect(portfolio.trades.sole).to have_attributes(shares: 5, price_per_share: 15)
  end

  it "brings back a deleted trade, saying it was deleted" do
    reads(entries.first(1))
    upload
    Trading::UseCases::DeleteTrade.call(user: user, trade_id: portfolio.trades.sole.id)

    preview
    expect(response.body).to include("Ya la habías borrado")
    post trade_imports_path, params: { contenido: carried }
    expect(portfolio.trades.kept.count).to eq(1)
    expect(portfolio.positions.open.sole.shares).to eq(0.5)
  end

  it "names what was left out even when he had the rest" do
    reads(entries.first(1))
    upload
    reads([ entries.first, entries.first.sub("VT  ", "NOPE") ])
    preview
    post preview_trade_import_path, params: { contenido: carried, skip_unknown: "1" }

    expect(response.body).to include("Ya tenías lo demás", "NOPE (1)")
    expect(response.body).not_to include("Ya tenías todo")
  end

  describe "against what the statement says he held" do
    def held(**shares)
      rows = shares.map { |symbol, count| "#{symbol}   Some Company Inc   #{count}   $150.00   $75.00   $145.00   -$2.50   $72.50" }
      [ "Holdings", "Symbol   Description   Quantity   Market Price   Market Value", "*Cash   USD   $ --   $ --   $1.0", *rows, "Income", "Transaction" ]
    end

    it "says in one line that it matches" do
      reads(held(VT: "0.750000000") + entries)
      preview
      expect(response.body).to include("tus acciones cuadran")

      post trade_imports_path, params: { contenido: carried }
      preview
      expect(response.body).to include("Ya tenías todo", "tus acciones cuadran")
    end

    it "lists only what differs, and changes nothing" do
      create(:asset, symbol: "KO", name: "Coca-Cola")
      nvda = create(:asset, symbol: "NVDA", name: "Nvidia")
      create(:trade, portfolio: portfolio, asset: nvda, side: :buy, shares: 2, price_per_share: 100, currency: "USD", external_id: "bitso-statement:2026-09-01:NVDA:1", executed_at: Time.utc(2026, 9, 1))
      elsewhere = create(:asset, symbol: "VOO", name: "Vanguard 500")
      create(:trade, portfolio: portfolio, asset: elsewhere, side: :buy, shares: 10, price_per_share: 100, currency: "USD", executed_at: Time.utc(2026, 9, 1))
      reads(held(VT: "0.750000000", KO: "3.000000000") + entries)

      expect { preview }.not_to change(Trade, :count)
      check = response.parsed_body.at_css("section[aria-labelledby=no_cuadra]").text.squish
      expect(check).to include("Hay 2 que no cuadran", "Coca-Cola Tu reporte dice 3 y aquí tendrías 0", "Nvidia Tu reporte dice 0 y aquí tendrías 2")
      expect(check).not_to include("Vanguard 500")
    end

    it "names what the statement no longer lists though its purchase was typed by hand" do
      position = create(:position, portfolio: portfolio, asset: vt, shares: 0.5, avg_cost: 150)
      create(:trade, portfolio: portfolio, asset: vt, position: position, side: :buy, shares: 0.5, price_per_share: 150, currency: "USD", executed_at: Time.utc(2026, 10, 5, 15))
      create(:asset, symbol: "KO", name: "Coca-Cola")
      reads(held(KO: "0.000000000") + entries.first(1))
      preview
      expect(response.body).to include("Tu reporte dice 0 y aquí tendrías 0.5")
    end

    it "counts the statement in today's shares, and stays quiet over a list it cannot read" do
      SplitAdjustment.create!(asset: vt, ex_date: Date.new(2026, 11, 2), ratio_from: 1, ratio_to: 10)
      reads(held(VT: "0.750000000") + entries)
      preview
      expect(response.body).to include("tus acciones cuadran")

      reads(held(VT: "???") + entries)
      preview
      expect(response.body).not_to include("cuadra")
    end
  end

  it "closes the purchase and the sale he said he would make, telling him first" do
    nvda = create(:asset, symbol: "NVDA", name: "Nvidia")
    held = create(:position, portfolio: portfolio, asset: nvda, shares: 2, avg_cost: 100)
    create(:trade, portfolio: portfolio, asset: nvda, position: held, side: :buy, shares: 2, price_per_share: 100, currency: "USD", executed_at: Time.utc(2026, 9, 1))
    buy = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 75, created_at: Time.utc(2026, 10, 4, 18))
    late = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 50, created_at: Time.utc(2026, 10, 20, 18))
    sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "all", created_at: Time.utc(2026, 10, 18, 18))
    reads([ entries.first, "10/19/2026   Trade Entry   sell   NVDA    2.000000000   $160.00   $320.00     $ --" ])
    preview

    expect(response.body.scan("Al guardar también cierro").size).to eq(2)
    expect([ buy, sale, late ].map { |decision| decision.reload.settled_at }).to all(be_nil)

    post trade_imports_path, params: { contenido: carried }
    expect([ buy, sale ].map { |decision| decision.reload.settled_at }).to all(be_present)
    expect(late.reload.settled_at).to be_nil
  end

  it "counts a trade typed on the last evening of the month, and imports a month whose name it cannot read" do
    evening = "10/31/2026   Trade Entry   buy    VT      0.500000000   $150.00   -$75.00    $ --"
    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 31), rate: 18)
    create(:trade, portfolio: portfolio, asset: vt, position: create(:position, portfolio: portfolio, asset: vt, shares: 0.5, avg_cost: 150), side: :buy, shares: 0.5, price_per_share: 150, currency: "USD", executed_at: Time.utc(2026, 11, 1, 1))
    holds = [ "Holdings", "VT   Some Company Inc   0.500000000   $150.00   $75.00   $145.00   -$2.50   $72.50", "Income" ]
    reads(holds + [ evening ])
    preview
    expect(response.body).to include("tus acciones cuadran")

    allow(PythonRunner).to receive(:call).and_return(Dry::Monads::Success("pages" => [ [ header.sub("OCTOBER", "OCTUBRE"), *holds, *entries ].join("\n") ]))
    preview
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("cuadran")
  end

  describe "a promise the file does not fully keep" do
    let(:nvda) { create(:asset, symbol: "NVDA", name: "Nvidia") }

    before do
      held = create(:position, portfolio: portfolio, asset: nvda, shares: 10, avg_cost: 100)
      create(:trade, portfolio: portfolio, asset: nvda, position: held, side: :buy, shares: 10, price_per_share: 100, currency: "USD", executed_at: Time.utc(2026, 9, 1))
      portfolio.exit_prices.create!(asset: nvda, side: "below", price: 80, set_at: Time.utc(2026, 9, 2))
    end

    def sells(shares, total) = "10/19/2026   Trade Entry   sell   NVDA    #{shares}.000000000   $160.00   $#{total}     $ --"

    it "leaves the sale open, and its exit watching, when he sold less" do
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "all", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(1, "160.00") ])
      upload

      expect(sale.reload.settled_at).to be_nil
      expect(portfolio.exit_prices.count).to eq(1)
    end

    it "closes the sale of half with about half" do
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "half", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(5, "800.00") ])
      upload

      expect(sale.reload.settled_at).to be_present
    end

    it "leaves the sale to him, exits untouched, when he bought again, planned to, or confirmed it by hand" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 21), rate: 18)
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "all", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(10, "1600.00"), "10/21/2026   Trade Entry   buy    NVDA    2.000000000   $150.00   -$300.00    $ --" ])
      preview
      expect(response.body).not_to include("Al guardar también cierro")

      plan = create(:decision, portfolio: portfolio, asset: nvda, kind: :buy, amount: 300, exit_side: "above", exit_price: 200, created_at: Time.utc(2026, 10, 15, 18))
      reads([ sells(10, "1600.00") ])
      preview
      expect(response.body).not_to include("Al guardar también cierro")

      Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: plan.id)
      upload
      expect(sale.reload.settled_at).to be_nil
      expect(portfolio.exit_prices.reload.map(&:price)).to include(200)
    end

    it "asks about an exit the price had passed when the purchase was uploaded" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 21), rate: 18)
      nvda.update!(current_price: 90, price_updated_at: Time.current)
      plan = create(:decision, portfolio: portfolio, asset: nvda, kind: :buy, amount: 300, exit_side: "below", exit_price: 95, created_at: Time.utc(2026, 10, 20, 18))
      portfolio.exit_prices.destroy_all
      reads([ "10/21/2026   Trade Entry   buy    NVDA    2.000000000   $150.00   -$300.00    $ --" ])
      upload

      expect(plan.reload.settled_at).to be_present
      expect(portfolio.exit_prices.reload.sole).to have_attributes(price: 95, crossed_price: 90)
    end

    it "leaves both open when he sold and bought it again as planned, and each closes by hand without losing the exit" do
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 21), rate: 18)
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "all", created_at: Time.utc(2026, 10, 18, 18))
      plan = create(:decision, portfolio: portfolio, asset: nvda, kind: :buy, amount: 300, exit_side: "above", exit_price: 200, created_at: Time.utc(2026, 10, 20, 18))
      reads([ sells(10, "1600.00"), "10/21/2026   Trade Entry   buy    NVDA    2.000000000   $150.00   -$300.00    $ --" ])
      upload
      expect([ sale, plan ].map { |decision| decision.reload.settled_at }).to all(be_nil)

      settle = ->(decision) { Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: decision.id) }
      settle.(plan)
      portfolio.exit_prices.find_by!(side: "above").move_to!(210)
      settle.(sale)
      expect(portfolio.exit_prices.reload.sole).to have_attributes(side: "above", price: 210)
    end

    it "closes the sale although he had bought that morning, before deciding" do
      position = portfolio.positions.sole
      create(:trade, portfolio: portfolio, asset: nvda, position: position, side: :buy, shares: 2, price_per_share: 100, currency: "USD", executed_at: Time.utc(2026, 10, 18, 15), created_at: Time.utc(2026, 10, 18, 16))
      position.update!(shares: 12)
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "half", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(6, "960.00") ])
      upload

      expect(sale.reload.settled_at).to be_present
    end

    it "closes a sale completed across two files" do
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "half", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(3, "480.00") ])
      upload
      expect(sale.reload.settled_at).to be_nil

      reads([ sells(3, "480.00"), sells(2, "320.00") ])
      upload
      expect(sale.reload.settled_at).to be_present
    end

    it "does not count what he had sold before deciding" do
      position = portfolio.positions.sole
      create(:trade, portfolio: portfolio, asset: nvda, position: position, side: :sell, shares: 5, price_per_share: 160, currency: "USD", executed_at: Time.utc(2026, 10, 18, 15), created_at: Time.utc(2026, 10, 18, 16))
      position.update!(shares: 5)
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "half", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(1, "160.00") ])
      upload

      expect(sale.reload.settled_at).to be_nil
    end

    it "closes a sale completed across two files" do
      sale = create(:decision, portfolio: portfolio, asset: nvda, kind: :sell, part: "half", created_at: Time.utc(2026, 10, 18, 18))
      reads([ sells(3, "480.00") ])
      upload
      expect(sale.reload.settled_at).to be_nil

      reads([ sells(3, "480.00"), sells(2, "320.00") ])
      upload
      expect(sale.reload.settled_at).to be_present
    end

    it "leaves no exit for what he bought and sold in the same file" do
      plan = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 75, exit_side: "above", exit_price: 200, created_at: Time.utc(2026, 10, 4, 18))
      reads([ entries.first, "10/19/2026   Trade Entry   sell   VT      0.500000000   $160.00   $80.00     $ --" ])
      upload

      expect(plan.reload.settled_at).to be_present
      expect(portfolio.exit_prices.where(asset: vt)).to be_empty
    end
  end

  it "refuses the whole file when one trade cannot be read, or its amount does not add up" do
    [ "10/20/2026   Trade Entry   buy    VT      ???   $150.00   -$75.00    $ --",
      "10/20/2026   Trade Entry   buy    VT      0.500000000   $150.00   -$95.00    $ --",
      "10/20/2026   Trade Entry   buy    VT x#{" " * 2_000}!" ].each do |broken|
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
