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

  it "asks nothing when no trade lacks its rate" do
    trade.update!(fx_rate_at_execution: 18)
    described_class.call({})

    expect(a_request(:get, /banxico/)).not_to have_been_made
  end
end
