require "rails_helper"

RSpec.describe Notifications::UseCases::UpdatePreferences do
  let(:user) { create(:user) }

  describe ".call" do
    it "creates and updates the preference when none exists" do
      pref = described_class.call(user: user, params: { email_digest: true, urgent_email: true })

      expect(pref.email_digest).to be true
      expect(pref.urgent_email).to be true
    end

    it "updates an existing preference in place" do
      create(:alert_preference, user: user, email_digest: false)
      pref = described_class.call(user: user, params: { email_digest: true })

      expect(pref.email_digest).to be true
    end

    it "keeps the morning summary off until it is asked for" do
      expect(described_class.call(user: user, params: { email_digest: true }).daily_push).to be false
      expect(described_class.call(user: user, params: { daily_push: true }).daily_push).to be true
    end

    it "ignores params not in the allowed slice (mass-assignment guard)" do
      pref = described_class.call(user: user, params: { email_digest: true, unknown_param: "hack" })
      expect(pref.email_digest).to be true
    end

    it "cannot be reassigned to another user through params" do
      other = create(:user)
      pref = described_class.call(user: user, params: { email_digest: true, user_id: other.id })

      expect(pref.user_id).to eq(user.id)
    end
  end
end
