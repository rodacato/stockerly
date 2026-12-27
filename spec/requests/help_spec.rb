require "rails_helper"

RSpec.describe "Help", type: :request do
  let(:user) { create(:user) }

  describe "GET /help" do
    it "renders for a logged-in user" do
      login_as(user)
      get help_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Ayuda y soporte")
      expect(response.body).to include("Software en desarrollo")
      expect(response.body).to include(I18n.t("shared.welcome_body.bug_enlace"))
    end

    # /report-bug was a hosted-beta surface: it mailed the maintainer's inbox
    # from whatever instance rendered it, and ADR-0010 dropped that audience.
    # A bug goes to the public tracker now, which the owner of any instance
    # can actually read.
    it "renders inside the app's one main landmark, titled once per breakpoint" do
      login_as(user)
      get help_path

      page = response.parsed_body
      expect(page.css("main").size).to eq(1)
      expect(page.css("h1").map { |h| h.text.strip }).to eq([ "Ayuda y soporte", "Ayuda y soporte" ])
      expect(page.at_css("header a[href='#{settings_path}']")).to be_present
    end

    it "is reachable from the Ajustes hub" do
      login_as(user)
      get settings_path

      expect(response.parsed_body.at_css("a[href='#{help_path}']")).to be_present
    end

    it "keeps the Ajustes tab lit, like the hub's other pages" do
      login_as(user)

      [ help_path, settings_backup_path ].each do |path|
        get path
        expect(response.parsed_body.at_css("a[aria-current='page'][href='#{settings_path}']")).to be_present, path
      end
    end

    it "sends a bug to the issue tracker rather than to somebody else's inbox" do
      login_as(user)
      get help_path

      expect(response.body).to include(Stockerly::ISSUES_URL)
      expect(response.body).not_to include("/report-bug")
    end

    it "opens the first-movement card where a movement can be registered" do
      login_as(user)
      get help_path

      expect(response.body).to include(%(href="#{new_trade_path}"))
    end

    it "opens the watchlist card where an asset can be found and followed" do
      login_as(user)
      get help_path

      expect(response.body).to include(%(href="#{search_path}"))
    end

    it "sends a user who has not finished onboarding back into the wizard" do
      onboarding_pending = create(:user, onboarded_at: nil)
      login_as_without_onboarding(onboarding_pending)

      get help_path

      expect(response).to redirect_to(onboarding_start_path)
    end

    it "blocks anonymous users" do
      get help_path
      expect(response).to redirect_to(login_path)
    end
  end
end
