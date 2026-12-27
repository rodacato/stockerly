require "rails_helper"

RSpec.describe Administration::UseCases::Onboarding::LaunchInitialSync do
  let(:user) { create(:user) }

  it "adds the benchmark once and asks for rates and indices" do
    expect { described_class.call(user: user) }.to change { Asset.where(symbol: "SPY").count }.by(1)
      .and have_enqueued_job(RefreshFxRatesJob).and have_enqueued_job(SyncMarketIndicesJob)

    expect { described_class.call(user: user) }.not_to change(Asset, :count)
  end
end
