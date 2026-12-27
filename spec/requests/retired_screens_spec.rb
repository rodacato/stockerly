require "rails_helper"

# A bookmark or an old notification still leads somewhere.
RSpec.describe "Retired screens", type: :request do
  {
    "/panorama" => "/dashboard",
    "/signals" => "/dashboard",
    "/discover" => "/dashboard",
    "/settings/plan" => "/settings",
    "/portfolio" => "/holdings",
    "/assets" => "/holdings",
    "/positions" => "/holdings",
    "/alerts" => "/decisions"
  }.each do |old, replacement|
    it "sends #{old} to #{replacement}" do
      login_as(create(:user, onboarded_at: Time.current))

      get old

      expect(response).to redirect_to(replacement)
      follow_redirect!
      expect(response).to have_http_status(:ok)
    end
  end
end
