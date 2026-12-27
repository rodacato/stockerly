FactoryBot.define do
  factory :alert_rule do
    user
    asset_symbol { "AAPL" }
    condition { 0 }
    threshold_value { 200.0000 }
  end
end
