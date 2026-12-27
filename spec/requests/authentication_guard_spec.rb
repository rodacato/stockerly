require "rails_helper"

RSpec.describe "Authentication guard", type: :request do
  it "says why it sent you to login, rather than dropping you there silently" do
    get dashboard_path

    expect(flash[:info]).to eq(I18n.t("auth.flash.requiere_sesion"))
    expect(flash[:alert]).to be_nil
  end

  it "redirects /dashboard to login when not authenticated" do
    get dashboard_path
    expect(response).to redirect_to(login_path)
  end

  it "redirects /holdings to login when not authenticated" do
    get holdings_path
    expect(response).to redirect_to(login_path)
  end

  it "redirects /decisions to login when not authenticated" do
    get decisions_path
    expect(response).to redirect_to(login_path)
  end

  it "redirects /settings/account to login when not authenticated" do
    get edit_account_settings_path
    expect(response).to redirect_to(login_path)
  end
end
