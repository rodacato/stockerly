require "rails_helper"

RSpec.describe Trading::Domain::TradeLikeness do
  def same?(saved, file, saved_at: "2026-10-05", at: "2026-10-05", **printed)
    trade = build_stubbed(:trade, side: :buy, shares: saved[0], price_per_share: saved[1], executed_at: Time.zone.parse(saved_at))
    described_class.take([ trade ], asset_id: trade.asset_id, side: "buy", at: Time.zone.parse(at), shares: file[0].to_d, price: file[1].to_d, **printed).present?
  end

  it "sees through a price printed in cents, however cheap the share" do
    expect(same?([ 10_000, 0.1249 ], [ "10000", "0.12" ])).to be(true)
    expect(same?([ 100, 150.12 ], [ "100", "150.1237" ])).to be(true)
    expect(same?([ 1_000, 15.0124 ], [ "100", "150.12" ], amount: "15012.37".to_d)).to be(true)
    expect(same?([ 1_000, 15.0124 ], [ "100", "150.12" ])).to be(true)
    expect(same?([ 1_000, 15.012 ], [ "100", "150.12" ], amount: "15012.37".to_d)).to be(true)
  end

  it "sees through a price too small for the column that keeps it" do
    expect(same?([ 1_000_000, 0.0002 ], [ "1000000", "0.00023456" ])).to be(true)
  end

  it "does not confuse different sizes of a cheap asset" do
    expect(same?([ 1_000_000, 0.001 ], [ "2000000", "0.001" ])).to be(false)
    expect(same?([ 1_000, 0.10 ], [ "1040", "0.10" ])).to be(false)
    expect(same?([ 1_000_000, 0.001 ], [ "1000000", "0.005" ])).to be(false)
    expect(same?([ 10_000, 0.1249 ], [ "10000", "0.12" ], amount: "1200".to_d)).to be(false)
  end

  it "compares days like with like" do
    expect(same?([ 1, 150 ], [ "1", "150" ], at: "2026-10-06T01:00Z")).to be(true)
    expect(same?([ 1, 150 ], [ "1", "150" ], saved_at: "2026-10-05T02:00Z", at: "2026-10-06T01:00Z")).to be(false)
    expect(same?([ 1, 150 ], [ "1", "150" ], at: "2026-10-06")).to be(false)
  end
end
