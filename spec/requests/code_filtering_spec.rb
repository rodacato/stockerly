require "rails_helper"

RSpec.describe "Codes in the logs", type: :request do
  def logged = request.filtered_parameters["code"]

  it "filters the two-factor code and the recovery code" do
    user = create(:user, :with_totp, password: "password123", onboarded_at: Time.current)
    post login_path, params: { email: user.email, password: "password123" }

    [ two_factor_path, recovery_code_path ].each do |path|
      post path, params: { code: "123456" }
      expect(logged).to eq("[FILTERED]")
    end
  end

  it "filters the code that turns two-factor on" do
    login_as(create(:user, onboarded_at: Time.current))
    post two_factor_setup_path, params: { code: "123456" }

    expect(logged).to eq("[FILTERED]")
  end
end
