module MarketData
  module UseCases
    # Asks for the risks of the companies whose last report nobody has read, a few per run: each
    # reading costs the owner money. One that keeps coming back unusable is asked for a few times.
    class RequestRiskReadings < SimpleUseCase
      ATTEMPTS = 3
      PER_RUN = 5

      def call(assets:)
        waiting = assets.select { |asset| to_read?(asset) }.first(PER_RUN)
        waiting.each { |asset| EventBus.publish(Events::ReportsFiled.new(asset_id: asset.id)) }
        waiting.size
      end

      private

      def to_read?(asset)
        latest = CompanyReport.where(asset: asset).newest_first.first
        check = ReportCheck.find_by(asset: asset)
        latest.present? && check.present? && check.read_accession != latest.accession && check.attempts < ATTEMPTS
      end
    end
  end
end
