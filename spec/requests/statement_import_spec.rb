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
  def upload = preview.then { confirm }

  # What the browser would send: what comes marked, or the same answer for every doubt.
  def confirm(answer = nil)
    marked = response.parsed_body.css("input[type=radio]").select { |radio| answer ? radio["value"] == answer : radio["checked"] }
    post trade_imports_path, params: { contenido: carried }.merge(marked.to_h { |radio| [ radio["name"], radio["value"] ] })
  end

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
    expect(response.body).to include("Mismo día y precio, otra cantidad")
    expect(response.body).not_to include("Mismo día y mismo monto")
  end

  it "says a trade typed by hand was deleted when its own export brings it back" do
    typed = create(:trade, portfolio: portfolio, asset: vt, side: :buy, shares: 1, price_per_share: 150, currency: "USD", executed_at: Time.utc(2026, 10, 5), discarded_at: 1.hour.ago)
    id = Trading::Domain::TradeIdentity.of(typed)
    post preview_trade_import_path, params: { contenido: "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id\nVT,buy,1,150,USD,2026-10-05,#{id}\nVT,buy,1,150,USD,2026-10-05,other" }

    expect(response.body.scan("Ya la habías borrado").size).to eq(1)
  end

  describe "a purchase typed by hand with another price" do
    let(:holds) { [ "Holdings", "VT   Some Company Inc   0.500000000   $150.00   $75.00   $145.00   -$2.50   $72.50", "Income" ] }
    let(:typed) { portfolio.trades.kept.find_by(price_per_share: 155) }

    def type(**attributes) = Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "VT", side: "buy", shares: 0.5, price_per_share: 155, executed_at: "2026-10-05", **attributes })

    before do
      type
      reads(holds + entries.first(1))
      preview
    end

    it "shows both and saves nothing until he answers" do
      expect(response.parsed_body.at_css("section[aria-labelledby=dudas]").text.squish).to include("otro precio", "En el archivo: Compra del 5 oct 2026: 0.5 a 150 USD", "La que tienes: Compra del 5 oct 2026: 0.5 a 155 USD")
      expect(response.body).to include("Si corriges con el archivo lo que te pregunto arriba:", "tus acciones cuadran")

      expect { confirm }.not_to(change { portfolio.trades.pluck(:price_per_share) })
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Te falta decidir")
    end

    it "corrects his, and does not ask again" do
      confirm("file")
      expect(flash[:notice]).to eq("Corregí 1 movimiento.")
      expect(portfolio.trades.sole).to have_attributes(price_per_share: 150, total_amount: 75)
      expect(portfolio.positions.sole).to have_attributes(shares: 0.5, avg_cost: 150)

      preview
      expect(response.body).to include("Ya tenías todo")
    end

    it "leaves his as it is" do
      confirm("mine")
      expect(flash[:notice]).to eq("Tus movimientos se quedaron como estaban.")
      expect(portfolio.trades.sole).to have_attributes(price_per_share: 155, external_id: nil)
    end

    it "keeps the rate he typed, and knows the trade in a backup from before" do
      typed.update!(fx_rate_at_execution: 18.9)
      backup = "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id\nVT,buy,0.5,155,USD,2026-10-05,#{Trading::Domain::TradeIdentity.of(typed)}"
      confirm("file")
      expect(portfolio.trades.sole.fx_rate_at_execution).to eq(18.9)

      post preview_trade_import_path, params: { contenido: backup }
      expect(response.body).to include("Ya tenías todo")
    end

    it "keeps both when they are two" do
      confirm("both")
      expect(portfolio.trades.pluck(:price_per_share)).to contain_exactly(150, 155)
      expect(portfolio.positions.sole.shares).to eq(1)
    end

    it "asks again when his trade is another one by the time he answers" do
      typed.discard!
      type(price_per_share: 157)

      expect { confirm("file") }.not_to change(Trade, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "corrects a quantity before the sale that needs it, and refuses one that leaves a sale short" do
    type = ->(side, shares, day) { Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "VT", side: side, shares: shares, price_per_share: 150, executed_at: day }) }
    type.("buy", 0.2, "2026-10-05")
    reads([ entries.first, "10/19/2026   Trade Entry   sell   VT      0.400000000   $160.00   $64.00     $ --" ])
    preview
    confirm("file")
    expect(portfolio.positions.sole.shares).to eq(0.1)

    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 11, 2), rate: 18)
    type.("buy", 3, "2026-11-02")
    type.("sell", 3, "2026-11-03")
    post preview_trade_import_path, params: { contenido: "asset_symbol,side,shares,price_per_share,currency,executed_at\nVT,buy,1,150,USD,2026-11-02" }
    expect { confirm("file") }.not_to(change { portfolio.trades.kept.sum(:shares) })
    expect(flash[:alert]).to include("no cuadran", "VT")
  end

  describe "with everything he answers taken together" do
    let(:csv) { "asset_symbol,side,shares,price_per_share,currency,executed_at" }

    def type(side, shares, day, price: 150) = Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "VT", side: side, shares: shares, price_per_share: price, executed_at: day })

    def paste(*rows, answer: "file")
      post preview_trade_import_path, params: { contenido: [ csv, *rows ].join("\n") }
      confirm(answer)
    end

    it "corrects a purchase and its sale, which alone would leave the sale short" do
      type("buy", 0.5, "2026-10-05")
      type("sell", 0.5, "2026-10-19")
      paste("VT,buy,0.4,150,USD,2026-10-05", "VT,sell,0.4,150,USD,2026-10-19")

      expect(flash[:notice]).to eq("Corregí 2 movimientos.")
      expect(portfolio.positions.sole).to have_attributes(status: "closed", shares: 0)
    end

    it "corrects a sale that needs a purchase the file brings" do
      type("buy", 0.5, "2026-10-05")
      type("sell", 0.5, "2026-10-19")
      post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,0.3,140,USD,2026-10-05", "VT,sell,0.8,150,USD,2026-10-19" ].join("\n") }
      confirm("file")

      expect(portfolio.trades.count).to eq(3)
      expect(portfolio.positions.sole).to have_attributes(status: "closed", shares: 0)
    end

    it "opens again what a smaller sale leaves" do
      type("buy", 0.5, "2026-10-05")
      type("sell", 0.5, "2026-10-19")
      paste("VT,sell,0.4,150,USD,2026-10-19")

      expect(portfolio.positions.sole).to have_attributes(status: "open", shares: 0.1, closed_at: nil)
    end

    it "refuses what a holding without all its trades cannot give" do
      position = create(:position, portfolio: portfolio, asset: vt, shares: 5, avg_cost: 100)
      create(:trade, portfolio: portfolio, asset: vt, position: position, side: :sell, shares: 2, price_per_share: 150, currency: "USD", executed_at: Time.utc(2026, 10, 19))
      paste("VT,sell,8,150,USD,2026-10-19")

      expect(flash[:alert]).to include("no cuadran")
      expect(position.reload.shares).to eq(5)
    end

    it "asks before refusing a sale that his own mistyped one leaves without shares" do
      type("buy", 1, "2026-10-05")
      type("sell", 1, "2026-10-19")
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 20), rate: 18)
      paste("VT,sell,0.6,150,USD,2026-10-19", "VT,sell,0.4,160,USD,2026-10-20")

      expect(portfolio.trades.sells.pluck(:shares)).to contain_exactly(0.6, 0.4)
      expect(portfolio.positions.sole).to have_attributes(status: "closed", shares: 0)
    end

    it "closes no promise about an asset in doubt" do
      type("buy", 10, "2026-10-05")
      portfolio.exit_prices.create!(asset: vt, side: "below", price: 80)
      sale = create(:decision, portfolio: portfolio, asset: vt, kind: :sell, part: "all", created_at: Time.utc(2026, 10, 18, 18))
      paste("VT,buy,12,150,USD,2026-10-05", "VT,sell,10,160,USD,2026-10-19")

      expect(sale.reload.settled_at).to be_nil
      expect(portfolio.positions.sole.shares).to eq(2)
      expect(portfolio.exit_prices.count).to eq(1)
    end

    it "closes the purchase he planned though another of the same asset is in doubt" do
      type("buy", 0.5, "2026-10-05")
      FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 12), rate: 18)
      plan = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 75, exit_side: "below", exit_price: 120, created_at: Time.utc(2026, 10, 10, 18))
      post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,0.5,150,USD,2026-10-05", "VT,buy,0.5,150,USD,2026-10-12" ].join("\n") }
      expect(response.body).to include("Al guardar también cierro")
      confirm

      expect(plan.reload.settled_at).to be_present
      expect(portfolio.exit_prices.sole.price).to eq(120)
      expect(portfolio.trades.count).to eq(2)
    end

    it "does not close the purchase he planned with one that may be a trade he had" do
      type("buy", 0.5, "2026-10-12")
      plan = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 75, created_at: Time.utc(2026, 10, 10, 18))
      paste("VT,buy,0.5,150,USD,2026-10-12", answer: "mine")

      expect(plan.reload.settled_at).to be_nil
    end

    describe "a purchase he typed with another day" do
      before do
        type("buy", 0.3, "2026-10-12", price: 140)
        FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 13), rate: 18)
      end

      it "asks, and saves nothing until he answers" do
        paste("VT,buy,0.3,140,USD,2026-10-13", answer: nil)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("Misma cantidad y precio, otro día", "Compra del 13 oct 2026", "Compra del 12 oct 2026")

        confirm("mine")
        expect(portfolio.trades.sole.executed_at.to_date).to eq(Date.new(2026, 10, 12))
      end

      it "keeps both when they are two" do
        paste("VT,buy,0.3,140,USD,2026-10-13", answer: "both")
        expect(portfolio.positions.sole.shares).to eq(0.6)
      end

      it "closes the purchase he planned with it once he says they are two" do
        plan = create(:decision, portfolio: portfolio, asset: vt, kind: :buy, amount: 42, exit_side: "below", exit_price: 120, created_at: Time.utc(2026, 10, 12, 18))
        paste("VT,buy,0.3,140,USD,2026-10-13", answer: "both")

        expect(plan.reload.settled_at).to be_present
        expect(portfolio.exit_prices.sole.price).to eq(120)
        expect(flash[:notice]).to include("También cerré lo que tenías pendiente")
      end

      it "pairs it with the row of the closest day" do
        FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 10), rate: 18)
        paste("VT,buy,0.3,140,USD,2026-10-10", "VT,buy,0.3,140,USD,2026-10-13", answer: "mine")

        expect(portfolio.trades.pluck(:executed_at).map(&:to_date)).to contain_exactly(Date.new(2026, 10, 10), Date.new(2026, 10, 12))
      end

      it "goes to the row that is equal but for its day before one of its day at another price" do
        paste("VT,buy,0.3,141,USD,2026-10-12", "VT,buy,0.3,140,USD,2026-10-13", answer: "mine")

        expect(portfolio.trades.pluck(:price_per_share)).to contain_exactly(140, 141)
      end

      it "counts the days of an evening trade in Mexico" do
        post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,0.3,140,USD,2026-10-16T01:30:00Z" ].join("\n") }
        expect(response.body).to include("Misma cantidad y precio, otro día")
      end

      it "takes it once, for the row of its own day" do
        paste("VT,buy,0.3,140,USD,2026-10-12", "VT,buy,0.3,140,USD,2026-10-13", answer: nil)
        expect(portfolio.trades.pluck(:executed_at).map(&:to_date)).to contain_exactly(Date.new(2026, 10, 12), Date.new(2026, 10, 13))
      end

      it "does not ask about one further away, or at another price" do
        FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 10, 16), rate: 18)
        paste("VT,buy,0.3,140,USD,2026-10-16", "VT,buy,0.3,141,USD,2026-10-13", answer: nil)
        expect(portfolio.trades.count).to eq(3)
      end
    end

    it "does not read a fee in pesos as one in dollars" do
      type("buy", 0.5, "2026-10-05").value!.update!(currency: "MXN", price_per_share: 2_700, fee: 50)
      paste("VT,buy,0.5,150,USD,2026-10-05")

      expect(portfolio.trades.sole).to have_attributes(currency: "USD", price_per_share: 150, fee: 0)
    end

    it "knows an order filled in parts that he typed as one" do
      type("buy", 3, "2026-10-05")
      paste(*[ "VT,buy,1,150,USD,2026-10-05" ] * 3, answer: nil)

      expect(portfolio.positions.sole.shares).to eq(3)
      expect(portfolio.trades.count).to eq(1)
    end

    it "knows an order filled in more parts than it tries to combine" do
      type("buy", 12, "2026-10-05")
      paste(*[ "VT,buy,1,150,USD,2026-10-05" ] * 12, answer: nil)

      expect(portfolio.trades.sole.shares).to eq(12)
    end

    it "corrects the price of what he sold out while the file buys it again" do
      type("buy", 5, "2026-10-05")
      type("sell", 5, "2026-10-19")
      post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,5,140,USD,2026-10-05", "VT,buy,2,170,USD,2026-10-19" ].join("\n") }
      confirm("file")

      expect(portfolio.positions.closed.sole.trades.buys.sole.price_per_share).to eq(140)
      expect(portfolio.positions.open.sole.shares).to eq(2)
    end

    it "knows those parts beside another purchase of that day" do
      type("buy", 3, "2026-10-05")
      paste(*[ "VT,buy,1,150,USD,2026-10-05" ] * 3, "VT,buy,2.5,140,USD,2026-10-05", answer: nil)

      expect(portfolio.trades.pluck(:shares)).to contain_exactly(3, 2.5)
    end

    it "corrects the nearest of two he typed that day, and keeps what it said" do
      type("buy", 1, "2026-10-05", price: 100)
      type("buy", 1, "2026-10-05", price: 150)
      paste("VT,buy,1,145,USD,2026-10-05")

      expect(portfolio.trades.pluck(:price_per_share)).to contain_exactly(100, 145)
      expect(JSON.parse(AuditLog.where(action: "trade_updated").sole.changes_data)).to include("price_per_share" => "150.0")
    end

    it "never leaves two holdings of one asset open" do
      %w[2026-10-05 2026-10-19].each do |day|
        type("buy", 5, day)
        type("sell", 5, day, price: 160)
      end
      paste("VT,sell,4,160,USD,2026-10-05", "VT,sell,4,160,USD,2026-10-19")

      expect(flash[:alert]).to include("no cuadran")
      expect(portfolio.positions.open).to be_empty
    end

    it "corrects nothing across a split it has not applied" do
      type("buy", 10, "2026-10-05", price: 11)
      type("sell", 10, "2026-10-05", price: 12)
      split = "asset_symbol,side,shares,price_per_share,currency,executed_at,splits_applied\nVT,buy,10,10,USD,2026-10-05,2026-11-02 1:10"
      post preview_trade_import_path, params: { contenido: split }

      expect { confirm("file") }.not_to(change { portfolio.trades.pluck(:shares, :price_per_share) })
      expect(SplitAdjustment.count).to eq(0)
    end

    it "tells apart the prices of something cheap" do
      type("buy", 100_000, "2026-10-05", price: 0.0012)
      post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,100000,0.0014,USD,2026-10-05" ].join("\n") }

      expect(response.body).to include("a 0.0014 USD", "a 0.0012 USD")
    end

    it "pairs each row with the likest of his" do
      type("buy", 2, "2026-10-05", price: 100)
      post preview_trade_import_path, params: { contenido: [ csv, "VT,buy,1,100,USD,2026-10-05", "VT,buy,2,105,USD,2026-10-05" ].join("\n") }

      expect(response.body).to include("Mismo día y cantidad, otro precio", "a 105 USD")
      expect(response.body).not_to include("otra cantidad")
    end
  end

  it "does not refuse a file for a sale he deleted, nor say it matches what stays deleted" do
    reads([ "Holdings", "VT   Some Company Inc   0.500000000   $150.00   $75.00   $145.00   -$2.50   $72.50", "Income" ] + entries.first(1))
    upload
    Trading::UseCases::DeleteTrade.call(user: user, trade_id: portfolio.trades.sole.id)
    preview
    expect(response.body).to include("Tu reporte dice 0.5 y aquí tendrías 0")

    create(:trade, portfolio: portfolio, asset: vt, side: :sell, shares: 0.25, price_per_share: 160, currency: "USD", executed_at: Time.utc(2026, 10, 19), discarded_at: 1.hour.ago)
    reads([ entries.last ])
    preview
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Ya la habías borrado")
  end

  it "does not count twice a pasted row that equals a saved trade, unless he says they are two" do
    csv = "asset_symbol,side,shares,price_per_share,currency,executed_at\nVT,buy,0.5,150,USD,2026-10-05"
    post trade_imports_path, params: { contenido: csv }
    ask = -> { post preview_trade_import_path, params: { contenido: csv } }

    ask.call
    expect { confirm }.not_to change(Trade, :count)
    ask.call
    expect { confirm("both") }.to change(Trade, :count).by(1)
  end

  it "previews a sale he already typed at another price without calling it oversold" do
    [ [ "buy", 150, "2026-10-05" ], [ "sell", 158, "2026-10-19" ] ].each { |side, price, day| Trading::UseCases::ExecuteTrade.call(user: user.reload, params: { asset_symbol: "VT", side: side, shares: 0.25, price_per_share: price, executed_at: day }) }
    reads([ entries.last ])
    preview
    expect(response.body).to include("Mismo día y cantidad, otro precio")

    confirm("file")
    expect(portfolio.trades.sells.sole).to have_attributes(price_per_share: 160, fee: 0.1)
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
    confirm
    expect(portfolio.trades.kept).to be_empty

    preview
    confirm("both")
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
