require "rails_helper"

RSpec.describe Trading::UseCases::KeepHolding do
  let(:portfolio) { create(:portfolio) }
  let(:asset) { create(:asset, current_price: 150) }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset) }

  def keep(replaces: nil, **params)
    described_class.call(portfolio: portfolio, asset: asset, params: { reason: "Sigue creciendo" }.merge(params), replaces: replaces)
  end

  def exits = portfolio.exit_prices.pluck(:side, :price).to_h

  it "saves the reason and the exit, with the price of the day" do
    decision = keep(exit_price: "135").value!

    expect(decision).to have_attributes(kind: "keep", reason: "Sigue creciendo", price: 150, exit_side: "below", exit_price: 135)
    expect(exits).to eq("below" => 135)
  end

  it "keeps one exit below and one above, each replaced on its own" do
    keep(exit_price: "135")
    keep(exit_price: "200")
    keep(exit_price: "120")

    expect(exits).to eq("below" => 120, "above" => 200)
    expect(portfolio.decisions.count).to eq(3)
  end

  it "leaves the exit alone when a new reason brings none" do
    keep(exit_price: "135")
    keep(reason: "Lo pensé mejor")

    expect(exits).to eq("below" => 135)
  end

  it "takes «no sé» as a reason, and keeps an exit written in words" do
    decision = keep(reason: "No sé", exit_note: "Si cambian al CEO").value!

    expect(decision).to have_attributes(reason: "No sé", exit_note: "Si cambian al CEO", exit_price: nil)
  end

  it "keeps what was written before when it is corrected" do
    first = keep.value!
    second = keep(reason: "Me equivoqué", replaces: first).value!

    expect(second.replaces).to eq(first)
    expect(first.reload.reason).to eq("Sigue creciendo")
  end

  it "refuses a price that is not one, zero, or today's, and writes nothing" do
    [ "noventa", "0", "150" ].each do |typed|
      expect(keep(exit_price: typed).failure).to match([ :validation, { exit_price: [ kind_of(String) ] } ])
    end
    expect(keep(reason: " ").failure.first).to eq(:validation)

    expect(portfolio.decisions).to be_empty
    expect(exits).to be_empty
  end

  it "counts an exit as reached by a price that arrived while it was being saved" do
    Asset.find(asset.id).update!(current_price: 130)
    keep(exit_price: "135")

    expect(portfolio.exit_prices.sole.crossed_price).to eq(130)
  end

  it "does not decide over a stale price, or over something not held" do
    asset.update!(price_updated_at: 5.days.ago)
    expect(keep.failure).to eq([ :stale_price, asset.symbol ])

    position.update!(status: :closed)
    expect(keep.failure).to eq([ :not_held, asset.symbol ])
  end
end
