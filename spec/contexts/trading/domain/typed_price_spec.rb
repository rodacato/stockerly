require "rails_helper"

RSpec.describe Trading::Domain::TypedPrice do
  it "reads a price the way a person types it" do
    typed = [ "90", "90.5", "90,5", "$90.50", "1,250", "1,250.50", " 120 USD " ]
    expect(typed.map { |text| described_class.parse(text) }).to eq([ 90, 90.5, 90.5, 90.5, 1250, 1250.5, 120 ].map(&:to_d))
  end

  it "keeps a small decimal small, whatever the separator" do
    expect([ "0,125", "0.125", "1234,567" ].map { |text| described_class.parse(text) }).to eq([ 0.125, 0.125, 1234.567 ].map(&:to_d))
  end

  it "rounds to what is stored, and refuses what does not fit" do
    expect(described_class.parse("10.456", scale: 2)).to eq(10.46.to_d)
    expect(described_class.parse("0.00001")).to be_zero
    expect(described_class.parse("99999999999999")).to be_nil
  end

  it "refuses what is not one price" do
    expect([ nil, "", "noventa", "90-100", "-5", "1,25,0", "9.0.1" ].map { |text| described_class.parse(text) }).to all(be_nil)
  end
end
