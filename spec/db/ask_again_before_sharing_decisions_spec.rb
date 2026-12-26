require "rails_helper"
require Rails.root.join("db/migrate/20261226230000_ask_again_before_sharing_decisions.rb")

RSpec.describe AskAgainBeforeSharingDecisions do
  it "turns the sharing switch off and leaves the connection as it was" do
    kept = { "base_url" => "https://api.anthropic.com", "show_velita" => true }
    row = Integration.create!(provider_name: "Asistente", provider_type: "Assistant", connection_status: :connected, settings: kept.merge("read_holdings" => true))

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    expect(row.reload.settings).to eq(kept)
  end
end
