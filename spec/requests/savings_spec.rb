require "rails_helper"

RSpec.describe "Ahorro en pesos", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include CetesdirectoStatementText

  let(:user) { create(:user, onboarded_at: Time.current) }
  let!(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  around { |example| travel_to(Time.zone.local(2026, 12, 1, 18)) { example.run } }
  before { login_as(user) }

  def text = response.parsed_body.css("main").text.squish
  def preview(statement = cetesdirecto_text)
    allow(PythonRunner).to receive(:call).with("pdf_text.py", input: a_string_starting_with("%PDF-")).and_return(Dry::Monads::Success("pages" => [ statement ]))
    post preview_trade_import_path, params: { archivo: fixture_file_upload("bitso_statement.pdf", "application/pdf") }
  end
  def confirm = post(savings_statements_path, params: { mes_leido: response.parsed_body.at_css("[name=mes_leido]")["value"] })
  def load(...) = preview(...).then { confirm }

  it "asks for the statement when there is none" do
    get savings_path
    expect(text).to include("Todavía no conozco tu ahorro en pesos", "Subir mi estado de cuenta")
  end

  it "previews the month, saves it on confirm and keeps nothing personal" do
    expect { preview }.not_to change(SavingsStatement, :count)
    expect(text).to include("En noviembre de 2026 terminaste con 3,010 MXN", "Todavía no guardo nada", "CETES Vence el 3 dic 2026 998 MXN", "BONDDIA Sin fecha de vencimiento")
    expect(response.body).not_to match(/Ana Ejemplo|XXXX000000|Calle Inventada|0{18}/)

    confirm
    month = portfolio.savings_statements.sole
    expect(month).to have_attributes(period_end: Date.new(2026, 11, 30), closing_total: 3010, deposited: 500, withdrawn: 10, earned: 20)
    expect(month.purchases.size).to eq(2)
    expect([ month, *month.lots ].map(&:attributes).to_json).not_to match(/Ana|XXXX|Inventada|SVD/)

    expect(response).to redirect_to(savings_path)
    expect(flash.notice).to eq("Guardé noviembre de 2026.")
    get savings_path
    expect(text).to include("3,010 MXN", "Es lo que había el 30 de noviembre de 2026", "En noviembre ganó 20 MXN", "3 de diciembre de 2026 CETES 1,000 MXN", "30 de agosto de 2029 UDIBONO cerca de 515 MXN", "De lo demás, es lo que valía el 30 de noviembre")
  end

  it "replaces a month loaded again, saying so, and lets him delete it" do
    load
    preview
    expect(text).to include("Ya tenías noviembre de 2026")
    expect { confirm }.not_to(change { [ SavingsStatement.count, SavingsLot.count ] })

    expect { delete savings_statement_path(portfolio.savings_statements.sole) }.to change(SavingsLot, :count).to(0)
  end

  it "refuses a document that does not add up or has a line it cannot read" do
    [ cetesdirecto_text(total: "3,011.00"),
      cetesdirecto_text(movements: [ "03/11/26  03/11/26  SVD1  INGEFVO  PESOS  PESOS  0  0  0.00  0.00  500.00  400.00" ]),
      cetesdirecto_text(movements: [ "03/11/26  03/11/26  algo que no conozco" ]),
      cetesdirecto_text(lots: [ "CETES  261203  100  $9.98  ???" ]) ].each do |broken|
      preview(broken)
      expect(response).to have_http_status(:unprocessable_content)
      expect(text).to include("no tomé nada")
    end
    expect(SavingsStatement.count).to eq(0)
  end

  it "takes only what it previewed, and only for whom it was read" do
    post savings_statements_path, params: { mes_leido: "inventado" }
    expect(response).to redirect_to(new_trade_import_path(de: "cetesdirecto"))

    preview
    signed = response.parsed_body.at_css("[name=mes_leido]")["value"]
    delete logout_path
    login_as(create(:user, onboarded_at: Time.current).tap { |other| create(:portfolio, user: other) unless other.portfolio })
    expect { post savings_statements_path, params: { mes_leido: signed } }.not_to change(SavingsStatement, :count)
  end

  describe "what it says about the money" do
    it "beats inflation or not, and says so when the figure is missing or old" do
      load
      get savings_path
      expect(text).to include("Me falta el dato de inflación", "Tu UDIBONO paga la inflación y, además, cerca de 3.7%")

      InflationReading.create!(month: Date.new(2026, 8, 1), annual_rate: 4)
      expect(get(savings_path).then { text }).to include("Me falta el dato de inflación")

      InflationReading.create!(month: Date.new(2026, 11, 1), annual_rate: 3.8)
      expect(get(savings_path).then { text }).to include("Lo que tienes en CETES y BONDDIA paga cerca de 6.6% al año. Hasta noviembre, los precios subieron 3.8% en un año. Por ahora le gana")

      InflationReading.last.update!(annual_rate: 7)
      expect(get(savings_path).then { text }).to include("Por ahora no le gana")
    end

    it "says what matured since, and which month he can load now" do
      load
      travel_to(Time.zone.local(2027, 1, 8, 18))
      login_as(user)
      get savings_path

      expect(text).to include("De esos 3,010 MXN, cerca de 1,500 MXN ya vencieron", "Ya puedes subir el de diciembre")
    end
  end

  describe "the automatic purchases" do
    def scheduled(**given) = portfolio.scheduled_purchases.create!(created_at: Time.utc(2026, 10, 1), **given)
    def shown = get(savings_path).then { text }

    it "says which ones the statement does not show, and up to when it looked" do
      load
      scheduled(issuer: "CETES", amount: 500, month_day: 3)
      expect(shown).to include("Hasta el 25 de noviembre, tu estado de cuenta trae una compra por cada cargo")

      scheduled(issuer: "UDIBONO", amount: 900, month_day: 10)
      expect(shown).to include("no veo estas compras automáticas: 900 MXN para UDIBONO, del 10 de noviembre")
    end

    it "does not take a renewal of another size for the charge" do
      load
      scheduled(issuer: "CETES", amount: 500, month_day: 5)
      scheduled(issuer: "CETES", amount: 300, month_day: 4)
      expect(shown).to include("300 MXN para CETES, del 4 de noviembre")
      expect(shown).not_to include("500 MXN para CETES, del")
    end

    it "says nothing of a month before he wrote it down" do
      load
      scheduled(issuer: "UDIBONO", amount: 900, month_day: 10, created_at: Time.current)
      expect(shown).not_to include("no veo estas compras", "trae una compra por cada")
    end

    it "checks the last days of a month in the next statement" do
      load
      scheduled(issuer: "UDIBONO", amount: 900, month_day: 28)
      expect(shown).not_to include("no veo estas compras")

      portfolio.savings_statements.create!(provider: "cetesdirecto", period_start: Date.new(2026, 12, 1), period_end: Date.new(2026, 12, 31), opening_total: 0, closing_total: 0, cash: 0, deposited: 0, withdrawn: 0)
      expect(shown).to include("Hasta el 26 de diciembre", "del 28 de noviembre")
    end

    def month(from, to, *made)
      portfolio.savings_statements.create!(provider: "cetesdirecto", period_start: from, period_end: to, opening_total: 0, closing_total: 0, cash: 0, deposited: 0, withdrawn: 0,
                                           purchases: made.map { |issuer, on, amount| { issuer: issuer, series: "x", on: on, amount: amount } })
    end

    it "gives each charge the purchase closest to it" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "UDIBONO", "2026-11-11", 850 ], [ "UDIBONO", "2026-11-11", 1480 ])
      [ 1500, 900 ].each { |amount| scheduled(issuer: "UDIBONO", amount: amount, month_day: 10) }
      expect(shown).to include("trae una compra por cada cargo")
    end

    it "finds a purchase for every charge when the closest one belongs to another" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "CETES", "2026-11-03", 485 ], [ "CETES", "2026-11-06", 495 ])
      [ 2, 5 ].each { |day| scheduled(issuer: "CETES", amount: 500, month_day: day) }
      expect(shown).to include("trae una compra por cada cargo")
    end

    it "does not let a schedule written later take the purchase of an older one" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "CETES", "2026-11-11", 492 ])
      scheduled(issuer: "CETES", amount: 500, month_day: 11)
      scheduled(issuer: "CETES", amount: 500, month_day: 10, created_at: Time.utc(2026, 11, 20))
      expect(shown).to include("trae una compra por cada cargo")
    end

    it "does not ask about a charge moved to the last day of the month, nor for one he said failed" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "CETES", "2026-11-30", 492 ], [ "UDIBONO", "2026-11-27", 850 ])
      scheduled(issuer: "CETES", amount: 500, month_day: 1)
      failed, _made = [ 26, 27 ].map { |day| scheduled(issuer: "UDIBONO", amount: 900, month_day: day) }
      failed.charges.create!(due_on: Date.new(2026, 11, 26), happened: false)
      travel_to(Time.zone.local(2026, 12, 2, 18))
      expect(get(dashboard_path).then { text }).not_to include("¿Pasó el cargo")
    end

    it "asks in Hoy about one of two charges when only one purchase shows" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "CETES", "2026-11-27", 492 ])
      [ 26, 27 ].each { |day| scheduled(issuer: "CETES", amount: 500, month_day: day) }
      expect(get(dashboard_path).then { text }).to include("Tienes 1 cosa por contestar", "¿Pasó el cargo")
    end

    it "does not count last month's purchase twice" do
      made = %w[2026-11-04 2026-11-11 2026-11-18 2026-11-25].map { |on| [ "CETES", on, 492 ] }
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), *made)
      month(Date.new(2026, 12, 1), Date.new(2026, 12, 31))
      scheduled(issuer: "CETES", amount: 500, weekday: 1)
      scheduled(issuer: "CETES", amount: 500, month_day: 26)
      expect(shown).to include("500 MXN para CETES, del 26 de noviembre")
    end

    it "does not ask in Hoy about a charge the statement already shows" do
      month(Date.new(2026, 11, 1), Date.new(2026, 11, 30), [ "CETES", "2026-11-30", 492 ])
      scheduled(issuer: "CETES", amount: 500, month_day: 27)
      expect(get(dashboard_path).then { text }).not_to include("¿Pasó el cargo")

      scheduled(issuer: "UDIBONO", amount: 900, month_day: 27)
      expect(get(dashboard_path).then { text }).to include("¿Pasó el cargo de 900 MXN")
    end

    it "keeps what he typed when it cannot save it" do
      post scheduled_purchases_path, params: { issuer: "UDIBONO", amount: "novecientos", cuando: "m10" }
      expect(response).to have_http_status(:unprocessable_content)
      form = response.parsed_body.at_css("details[open]")
      expect(form.at_css("[role=alert]").text).to include("Escribe cuántos pesos")
      expect(form.at_css("[name=amount]")["value"]).to eq("novecientos")
      expect(form.css("option[selected]").pluck("value")).to eq(%w[UDIBONO m10])

      post scheduled_purchases_path, params: { issuer: "UDIBONO", amount: "$ 1,900", cuando: "m10" }
      expect(portfolio.scheduled_purchases.sole.amount).to eq(1900)
    end

    it "reads the cents however he writes them" do
      [ "500,50", "$500.50", "1,250" ].each { |amount| post scheduled_purchases_path, params: { issuer: "CETES", amount: amount, cuando: "m10" } }

      expect(portfolio.scheduled_purchases.order(:id).pluck(:amount)).to eq([ 500.5, 500.5, 1250 ])
    end
  end

  it "compares only the instruments whose rate it understands, and shows the cash" do
    InflationReading.create!(month: Date.new(2026, 11, 1), annual_rate: 3.8)
    load(cetesdirecto_text(total: "6,498.00", lots: [ "CETES 270107 100 $9.98000000 $998.00 16% $9.93000000 3 6.90%", "BONDESF 290830 50 $100.00000000 $5,000.00 84% $99.0 900 0.20%" ]).sub("Total de efectivo:      $  0.00", "Total de efectivo:      $  500.00"))
    get savings_path
    expect(text).to include("Lo que tienes en CETES paga cerca de 6.9% al año", "Por ahora le gana", "Efectivo sin invertir 500 MXN")
  end

  it "refuses a period no statement has" do
    [ { from: "01/01/0001", to: "31/12/9999" }, { from: "01/12/2026", to: "31/12/2026" }, { from: "30/11/2026", to: "01/11/2026" } ].each do |period|
      preview(cetesdirecto_text(**period))
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "in Hoy" do
    def hoy = get(dashboard_path).then { text }

    it "announces what matures within a week, on Mexico City's day" do
      load
      expect(hoy).to include("Vence tu ahorro en CETES: 1,000 MXN")

      travel_to(Time.utc(2026, 12, 4, 3))
      expect(hoy).to include("Vence tu ahorro en CETES")
      travel_to(Time.utc(2026, 12, 4, 7))
      expect(hoy).not_to include("Vence tu ahorro")
      expect(text).to include("Hoy no tienes que hacer nada", "El 3 de diciembre te tocaba recibir 1,000 MXN de CETES")
      travel_to(Time.utc(2026, 12, 20))
      expect(hoy).not_to include("te tocaba recibir")
    end

    it "warns the day before a charge, asks afterwards, and stops once answered or stated" do
      post scheduled_purchases_path, params: { issuer: "CETES", amount: "1,500", cuando: "w4" }
      expect(hoy).not_to include("Te cobran")

      travel_to(Time.zone.local(2026, 12, 2, 18))
      expect(hoy).to include("Mañana", "Te cobran 1,500 MXN para CETES")
      travel_to(Time.zone.local(2026, 12, 4, 18))
      expect(hoy).to include("Tienes 1 cosa por contestar", "¿Pasó el cargo de 1,500 MXN para CETES del jueves 3 de diciembre?")

      purchase = portfolio.scheduled_purchases.sole
      patch scheduled_purchase_path(purchase), params: { due_on: "2026-12-03", happened: "0" }
      expect(purchase.charges.sole).not_to be_happened
      expect(hoy).not_to include("¿Pasó el cargo")
      expect(get(savings_path).then { text }).to include("Dijiste que el cargo del 3 de diciembre no pasó. Cambiar")

      travel_to(Time.zone.local(2026, 12, 11, 18))
      expect(hoy).to include("del jueves 10 de diciembre")
      portfolio.savings_statements.create!(provider: "cetesdirecto", period_start: Date.new(2026, 12, 1), period_end: Date.new(2026, 12, 31), opening_total: 0, closing_total: 0, cash: 0, deposited: 0, withdrawn: 0)
      expect(hoy).not_to include("¿Pasó el cargo")
    end

    it "takes no charge that was never due, nor half a schedule" do
      post scheduled_purchases_path, params: { issuer: "CETES", amount: "0", cuando: "w4" }
      post scheduled_purchases_path, params: { issuer: "CETES", amount: "10", cuando: "nunca" }
      expect(ScheduledPurchase.count).to eq(0)

      purchase = portfolio.scheduled_purchases.create!(issuer: "UDIBONO", amount: 900, month_day: 31)
      expect(purchase.due_in(Date.new(2027, 2, 1)..Date.new(2027, 3, 31))).to eq([ Date.new(2027, 2, 28), Date.new(2027, 3, 31) ])
      %w[2026-12-03 2026-12-31 ayer].each do |day|
        patch scheduled_purchase_path(purchase), params: { due_on: day, happened: "1" }
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  it "leaves with the backup" do
    load
    expect(Trading::Queries::Backup.new(user).to_h[:savings].sole).to include("closing_total" => 3010, lots: a_collection_including(a_hash_including("issuer" => "UDIBONO")))
  end
end
