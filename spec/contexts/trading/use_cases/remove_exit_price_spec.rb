require "rails_helper"

RSpec.describe Trading::UseCases::RemoveExitPrice do
  let(:portfolio) { create(:portfolio) }
  let(:asset) { create(:asset, current_price: 150) }

  it "removes only that exit and leaves it in the journal" do
    below = create(:exit_price, portfolio: portfolio, asset: asset, price: 120)
    above = create(:exit_price, portfolio: portfolio, asset: asset, side: "above", price: 200)

    described_class.call(portfolio: portfolio, exit_price_id: below.id)

    expect(portfolio.exit_prices).to contain_exactly(above)
    expect(portfolio.decisions.sole).to have_attributes(kind: "exit_removed", exit_side: "below", exit_price: 120)
  end

  it "does not reach another portfolio's exit" do
    foreign = create(:exit_price)

    expect { described_class.call(portfolio: portfolio, exit_price_id: foreign.id) }.to raise_error(ActiveRecord::RecordNotFound)
  end
end
