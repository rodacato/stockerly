require "rails_helper"

RSpec.describe "Guardar desde el navegador", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, password: "password123", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let!(:asset) { create(:asset, symbol: "ACME", name: "Acme", currency: "USD", current_price: 100, price_updated_at: Time.current) }
  let(:read) { { url: "https://news.example.test/a?b=1", title: "Acme <b>pierde</b> un cliente", quote: "Perdió a su \"mayor\" cliente" } }

  before { create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 90, status: :open) }

  def text = response.parsed_body.at_css("main").text.squish
  def save(**given) = post(saved_links_path, params: { **read, symbol: "ACME", **given })

  context "with a session" do
    before { login_as(user) }

    it "shows what it is about to save and writes nothing until he confirms" do
      expect { get new_saved_link_path(read) }.not_to change(SavedLink, :count)
      expect(text).to include("Acme <b>pierde</b> un cliente", "Perdió a su \"mayor\" cliente", "Guardar lo que leíste")
      expect(response.parsed_body.css("main b")).to be_empty
      expect(response.parsed_body.at_css("option[selected]")["value"]).to eq("ACME")

      2.times { save }
      expect(SavedLink.sole).to have_attributes(portfolio: portfolio, asset: asset, **read)
      follow_redirect!
      expect(text).to include("Lo que guardaste", "Acme <b>pierde</b> un cliente", "news.example.test")
      expect(response.parsed_body.at_css("section[aria-labelledby=guardaste] a")).to(satisfy { |link| link["rel"] == "noopener noreferrer" })
    end

    it "is there while he decides, newest first, with the rest folded" do
      5.times { |day| travel_to((5 - day).days.ago) { portfolio.saved_links.create!(asset: asset, url: "https://a.test/#{day}", title: "Nota #{day}") } }
      get market_asset_path("ACME", decidir: "keep")

      list = response.parsed_body.at_css("section[aria-labelledby=guardaste]")
      expect(list.css("li a").map(&:text)).to eq([ "Nota 4", "Nota 3", "Nota 2", "Nota 1", "Nota 0" ])
      expect(list.css("details li").size).to eq(2)
    end

    it "refuses what is not a page of the web, and an asset that is not there" do
      [ "javascript:alert(1)", "data:text/html,x", "file:///etc/passwd", "https://", "no es", "", "https://a.test/#{"x" * 2000}" ].each do |url|
        get new_saved_link_path(url: url)
        expect(text).to include("No recibí una página web")
        save(url: url)
        expect(response).to have_http_status(:unprocessable_content)
      end
      save(symbol: "NADA")
      expect(text).to include("Elige de cuál inversión habla.")
      expect(SavedLink.count).to eq(0)
      expect(portfolio.saved_links.build(asset: asset, url: "javascript:alert(1)//https://a.test")).not_to be_valid
    end

    it "survives odd parameters" do
      get new_saved_link_path(url: { a: 1 }, title: [ "x" ])
      expect(response).to have_http_status(:ok)
      get new_saved_link_path(url: "https://a.test/", quote: "ñ" * 5000)
      expect(response.parsed_body.at_css("[name=quote]")["value"].size).to eq(1000)
    end

    it "removes only his own" do
      save
      other = create(:user)
      theirs = (other.portfolio || create(:portfolio, user: other)).saved_links.create!(asset: asset, url: "https://b.test")
      delete saved_link_path(theirs)
      expect(response).to have_http_status(:not_found)
      delete saved_link_path(portfolio.saved_links.sole)
      expect(SavedLink.all).to eq([ theirs ])
    end

    it "explains the bookmark, which carries this instance's address" do
      get bookmark_saved_links_path
      expect(response.parsed_body.at_css("a[href^='javascript:']")["href"]).to include("http://www.example.com/saved_links/new", "getSelection")
    end
  end

  def log_in = post(login_path, params: { email: user.email, password: "password123" })

  it "asks to log in and keeps the link, once" do
    get new_saved_link_path(read)
    expect(response).to redirect_to(login_path)
    log_in
    expect(response).to redirect_to(new_saved_link_path(read))

    delete logout_path
    log_in
    expect(response).to redirect_to(dashboard_path)
  end

  it "keeps it when the session had run out" do
    login_as(user)
    travel_to(15.days.from_now) do
      get new_saved_link_path(read)
      expect(response).to redirect_to(login_path)
      log_in
      expect(response).to redirect_to(new_saved_link_path(read))
    end
  end

  it "leaves out of the session what does not fit in it" do
    get new_saved_link_path(url: "https://a.test/?#{"&" * 300}", title: "ñ" * 300, quote: "🙂\"\n" * 330)
    expect(response).to redirect_to(login_path)
    get new_saved_link_path(url: "https://a.test/?#{"&" * 1900}")
    expect(response).to redirect_to(login_path)
    get new_saved_link_path(url: "https://a.test/#{"x" * 900}", title: "ñ" * 300, quote: "🙂\"\n" * 330)
    log_in
    expect(response.location).to include("https%3A%2F%2Fa.test")
    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it "answers when the title fills the room left for the quote" do
    get new_saved_link_path(url: "https://a.test/#{"x" * 1600}", title: "t" * 300)
    expect(response).to redirect_to(login_path)
  end

  it "keeps it through the second step" do
    allow_any_instance_of(User).to receive(:otp_enrolled?).and_return(true)
    allow(Identity::UseCases::VerifyTotpCode).to receive(:call).and_return(Dry::Monads::Success(true))
    get new_saved_link_path(read)
    log_in
    expect(response).to redirect_to(two_factor_path)
    post two_factor_path, params: { code: "123456" }
    expect(response).to redirect_to(new_saved_link_path(read))
  end
end
