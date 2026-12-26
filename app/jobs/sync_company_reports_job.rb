# Looks once a day for what the companies he holds filed, a few new companies per run.
class SyncCompanyReportsJob < ApplicationJob
  include PausableSync
  include SyncLogging

  TASK = "Company Reports Sync".freeze
  NEW_PER_RUN = 5

  queue_as :default

  def perform
    return unless MarketData::Gateways::SecEdgarGateway.contact

    gateway = MarketData::Gateways::SecEdgarGateway.new
    assets = due
    unreachable = assets.select { |asset| MarketData::UseCases::SyncCompanyReports.call(asset: asset, gateway: gateway) in Dry::Monads::Failure[ :gateway_error, _ ] }
    MarketData::UseCases::RequestRiskReadings.call(assets: assets)
    report(TASK, "#{assets.size - unreachable.size} companies checked", unreachable: unreachable.map(&:symbol), total: assets.size)
  end

  private

  def due
    held = Asset.asset_type_stock.where(currency: "USD").joins(:positions).merge(Position.open).distinct.order(:symbol).to_a
    seen = ReportCheck.where(asset: held).pluck(:asset_id)
    known, unseen = held.partition { |asset| seen.include?(asset.id) }
    known + unseen.first(NEW_PER_RUN)
  end
end
