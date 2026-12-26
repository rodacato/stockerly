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

    get savings_path
    expect(text).to include("3,010 MXN", "Es lo que había el 30 de noviembre de 2026", "En noviembre ganó 20 MXN", "3 de diciembre de 2026 CETES 1,000 MXN", "30 de agosto de 2029 UDIBONO cerca de 515 MXN")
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
    expect(response).to redirect_to(new_trade_import_path)

    preview
    signed = response.parsed_body.at_css("[name=mes_leido]")["value"]
    delete logout_path
    login_as(create(:user, onboarded_at: Time.current).tap { |other| create(:portfolio, user: other) unless other.portfolio })
    expect { post savings_statements_path, params: { mes_leido: signed } }.not_to change(SavingsStatement, :count)
  end

  it "leaves with the backup" do
    load
    expect(Trading::Queries::Backup.new(user).to_h[:savings].sole).to include("closing_total" => 3010, lots: a_collection_including(a_hash_including("issuer" => "UDIBONO")))
  end
end
