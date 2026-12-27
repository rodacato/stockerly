require "rails_helper"

RSpec.describe "Empty state consistency", type: :request do
  let!(:user) { create(:user, email: "empty@example.com", password: "password123") }

  before { login_as(user) }

  describe "alerts empty state uses component" do
    it "renders standardized empty state for alert rules" do
      get alerts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Todavía no tienes reglas")
      expect(response.body).to include("notifications")
    end
  end
end
