require "rails_helper"

RSpec.describe MarketData::UseCases::SyncInflation do
  let(:gateway) { MarketData::Gateways::BanxicoGateway.new(api_key: "test_token") }

  def banxico(*datos)
    stub_request(:get, %r{series/SP30578/datos/2025-12-26/2026-12-26})
      .to_return(status: 200, headers: { "Content-Type" => "application/json" }, body: { bmx: { series: [ { idSerie: "SP30578", datos: datos.map { |fecha, dato| { fecha: fecha, dato: dato } } } ] } }.to_json)
  end

  def sync = described_class.call(to: Date.new(2026, 12, 26), gateway: gateway)

  it "stores each month once, and takes a correction" do
    banxico([ "01/10/2026", "3.75" ], [ "01/11/2026", "3.80" ], [ "01/12/2026", "N/E" ])
    expect(sync.value!).to eq(stored: 2)

    banxico([ "01/11/2026", "3.90" ])
    sync
    expect(InflationReading.order(:month).pluck(:annual_rate)).to eq([ 3.75, 3.9 ])
  end

  it "fails without data instead of storing a zero" do
    banxico([ "01/12/2026", "N/E" ])

    expect(sync).to be_failure
    expect(InflationReading.count).to eq(0)
  end
end
