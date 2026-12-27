require "rails_helper"

RSpec.describe Trading::Handlers::FillMissingRates do
  let!(:trade) { create(:trade, asset: create(:asset, :stock), currency: "USD", executed_at: Time.zone.local(2026, 3, 10, 12), fx_rate_at_execution: nil) }

  before do
    create(:integration, provider_name: "Banxico", api_key_encrypted: "token")
    stub_request(:get, %r{banxico\.org\.mx/SieAPIRest/service/v1/series/SF60653/datos/2026-03-03/})
      .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                 body: { bmx: { series: [ { idSerie: "SF60653", datos: [ { fecha: "09/03/2026", dato: "17.50" } ] } ] } }.to_json)
  end

  it "brings the rate of its day to a trade recorded without one" do
    described_class.call({})

    expect(trade.reload.fx_rate_at_execution).to eq(BigDecimal("17.5"))
  end

  it "leaves it empty while the key is missing" do
    Integration.find_by!(provider_name: "Banxico").update!(api_key_encrypted: nil)
    described_class.call({})

    expect(trade.reload.fx_rate_at_execution).to be_nil
  end

  it "tries a corrected key at once, though the wrong one was just refused" do
    breaker = GatewayChain.breaker_for("banxico")
    breaker.call { Dry::Monads::Failure([ :unauthorized, "no" ]) }
    described_class.call({})
    expect(trade.reload.fx_rate_at_execution).to be_nil

    described_class.call({ provider_name: "Banxico" })
    expect(trade.reload.fx_rate_at_execution).to eq(BigDecimal("17.5"))
  ensure
    breaker.reset!
  end

  it "asks for the day of a peso purchase, which dollars need, and only once" do
    trade.update!(currency: "MXN", fx_rate_at_execution: 1)
    2.times { described_class.call({}) }

    expect(FxRateHistory.rate_on(base: "USD", quote: "MXN", date: Date.new(2026, 3, 10))).to eq(BigDecimal("17.5"))
    expect(a_request(:get, /banxico/)).to have_been_made.once
  end

  it "values in dollars the first days of a peso purchase, even when the daily fix brought the rate" do
    trade.portfolio.user.update!(preferred_currency: "USD")
    trade.portfolio.update!(inception_date: Date.new(2026, 3, 10))
    trade.asset.update!(currency: "MXN")
    trade.update!(currency: "MXN", fx_rate_at_execution: 1)
    create(:asset_price_history, asset: trade.asset, date: Date.new(2026, 3, 10), close: 175)
    FxRateHistory.record(base: "USD", quote: "MXN", date: Date.new(2026, 3, 10), rate: 17.5, source: "banxico")
    described_class.call({})

    expect(trade.portfolio.snapshots.find_by!(date: Date.new(2026, 3, 10))).to have_attributes(currency: "USD", total_value: trade.shares * 10)
  end

  it "ignores a deleted trade" do
    trade.update!(discarded_at: Time.current)
    described_class.call({})

    expect(a_request(:get, /banxico/)).not_to have_been_made
  end

  it "runs again with every daily fix, so a day Banxico failed is not the last word" do
    load Rails.root.join("config/initializers/event_subscriptions.rb")
    stub_request(:get, /banxico/).to_return(status: 200, headers: { "Content-Type" => "application/json" }, body: { bmx: { series: [ { idSerie: "SF60653", datos: [ { fecha: "26/12/2026", dato: "17.10" } ] } ] } }.to_json)

    expect { SyncFxHistoryJob.perform_now }.to have_enqueued_job(ProcessEventJob).with("Trading::Handlers::FillMissingRates", anything)
  end

  it "asks nothing when no trade lacks its rate" do
    trade.update!(fx_rate_at_execution: 18)
    described_class.call({})

    expect(a_request(:get, /banxico/)).not_to have_been_made
  end
end
