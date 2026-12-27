# A failed check stays on the row until something asks again; the scheduled syncs never do.
class RecheckFailedSourcesJob < ApplicationJob
  def perform
    Integration.disconnected.where.not(last_failure_at: nil).where(provider_name: DataSourceRegistry.all.map(&:integration_name))
               .ids.each { |id| SyncIntegrationJob.perform_later(id) }
  end
end
