require "rails_helper"

RSpec.describe PriceAnchor do
  describe ".against_cost" do
    it "reads the price as a gain over what you paid" do
      result = described_class.against_cost(price: 184.20, cost: 120)

      expect(result.reference).to eq(120)
      expect(result.percent).to eq(53.5)
    end

    it "signs a price below cost negative" do
      expect(described_class.against_cost(price: 90, cost: 120).percent).to eq(-25.0)
    end

    it "returns nil rather than dividing by a cost of zero" do
      expect(described_class.against_cost(price: 100, cost: 0)).to be_nil
      expect(described_class.against_cost(price: 100, cost: nil)).to be_nil
      expect(described_class.against_cost(price: nil, cost: 100)).to be_nil
    end
  end
end
