FactoryBot.define do
  factory :exit_price do
    portfolio
    asset
    side { "below" }
    price { 120 }
  end
end
