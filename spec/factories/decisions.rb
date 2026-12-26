FactoryBot.define do
  factory :decision do
    portfolio
    asset
    kind { "keep" }
    reason { "La IA va a necesitar más chips" }
  end
end
