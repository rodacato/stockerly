require "rails_helper"

RSpec.describe DividendPayment, type: :model do
  subject(:payment) { build(:dividend_payment) }

  describe "validations" do
    it { is_expected.to be_valid }

    it "requires shares_held" do
      payment.shares_held = nil
      expect(payment).not_to be_valid
    end

    it "requires shares_held greater than 0" do
      payment.shares_held = 0
      expect(payment).not_to be_valid
    end

    it "requires total_amount" do
      payment.total_amount = nil
      expect(payment).not_to be_valid
    end
  end

  it "goes by the dividend's day, not by when it was worked out" do
    paid = create(:dividend_payment, dividend: create(:dividend, ex_date: Date.new(2026, 1, 10), pay_date: Date.new(2026, 2, 1)))
    late = create(:dividend_payment, dividend: create(:dividend, ex_date: Date.new(2026, 1, 15), pay_date: nil))

    expect(late.on).to eq(Date.new(2026, 1, 15))
    expect(described_class.recent).to eq([ paid, late ])
  end
end
