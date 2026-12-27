require "rails_helper"
require "rake"

RSpec.describe "stockerly:import_trades" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("stockerly:import_trades") }

  let(:task) { Rake::Task["stockerly:import_trades"] }

  it "reports a purchase whose day has no exchange rate" do
    create(:portfolio, user: create(:user, preferred_currency: "MXN"))
    create(:asset, :stock, symbol: "AAPL", currency: "USD")
    csv = Rails.root.join("tmp/import_trades_spec.csv")
    csv.write("asset_symbol,side,shares,price_per_share,executed_at,external_id,currency\nAAPL,buy,1,100,2025-12-08,order-1,USD\n")
    task.reenable

    expect { task.invoke(csv.to_s) }.to output(/invested unknown.*unrated  1/m).to_stdout
  ensure
    csv.delete
  end
end
