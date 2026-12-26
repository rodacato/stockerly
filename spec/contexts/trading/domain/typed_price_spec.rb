require "rails_helper"

RSpec.describe Trading::Domain::TypedPrice do
  it "reads a price the way a person types it" do
    typed = [ "90", "90.5", "90,5", "$90.50", "1,250", "1,250.50", " 120 USD " ]
    expect(typed.map { |text| described_class.parse(text) }).to eq([ 90, 90.5, 90.5, 90.5, 1250, 1250.5, 120 ].map(&:to_d))
  end

  it "refuses what is not one price" do
    expect([ nil, "", "noventa", "90-100", "-5", "1,25,0", "9.0.1" ].map { |text| described_class.parse(text) }).to all(be_nil)
  end
end
