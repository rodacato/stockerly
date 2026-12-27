require "rails_helper"

RSpec.describe "Onboarding · enrolling from inside the wizard", type: :request do
  let(:user) { create(:user) }

  before { login_as_without_onboarding(user) }

  # The step's whole point is the button. An account mid-wizard is not
  # `onboarded?`, so AuthenticatedController's guard would bounce it back to
  # step 1 — the step would lead to the beginning of the wizard it is inside.
  it "reaches the enrollment screen instead of being thrown back to step 1" do
    get totp_enrollment_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("<svg")
  end

  # Asserting on the CTA rather than on the page: the app layout renders an
  # "Ajustes" tab, so `not_to include(settings_path)` would fail for a reason
  # that has nothing to do with where the button goes.
  def cta_href(label)
    response.parsed_body.css("a").find { |a| a.text.strip == label }&.[](:href)
  end

  it "returns to the wizard's own step, not to Ajustes, once the codes are shown" do
    get totp_enrollment_path
    post totp_enrollment_path, params: { code: ROTP::TOTP.new(user.reload.otp_secret).now }
    follow_redirect!

    expect(cta_href("Ya los guardé, continuar")).to eq(onboarding_security_path)
  end

  it "offers the skip back into the wizard, not into Ajustes" do
    get totp_enrollment_path

    expect(cta_href("Ahora no")).to eq(onboarding_security_path)
  end

  it "says it is active and goes on to Hoy when he comes back enrolled" do
    enrolled = create(:user, :with_totp, onboarded_at: nil)
    delete logout_path
    login_as_without_onboarding(enrolled)
    complete_second_factor(enrolled)

    get onboarding_security_path

    expect(response.body).to include(I18n.t("onboarding.security.ya_activa"))
    expect(response.body).not_to include(totp_enrollment_path)
  end
end
