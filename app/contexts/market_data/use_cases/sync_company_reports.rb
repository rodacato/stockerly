module MarketData
  module UseCases
    # Looks for a company's new reports and keeps the part about its risks. Says so while the
    # last ones have not been read, a few times and no more: each reading costs the owner money.
    class SyncCompanyReports < ApplicationUseCase
      ATTEMPTS = 3

      def call(asset:, gateway: Gateways::SecEdgarGateway.new)
        check = ReportCheck.find_or_create_by!(asset: asset)
        filed = gateway.cik_of(asset.symbol).bind { |cik| gateway.reports_of(cik) }
        check.update!(checked_at: Time.current, listed: false) if filed in Dry::Monads::Failure[ :not_listed, _ ]
        return filed if filed.failure?

        failed = store(asset, check, filed.value!, gateway)
        check.update!(checked_at: Time.current, listed: true) if failed.nil?
        publish(Events::ReportsFiled.new(asset_id: asset.id)) if to_read?(asset, check)
        failed || Success(asset.symbol)
      end

      private

      # One that cannot be downloaded does not hold back the others; it is asked for again tomorrow.
      def store(asset, check, filed, gateway)
        known = CompanyReport.where(asset: asset).pluck(:accession)
        tried = filed.reject { |report| known.include?(report[:accession]) }.map do |report|
          gateway.document(report[:url]).fmap { |html| CompanyReport.create!(asset: asset, risk_text: Domain::RiskSection.call(html), **report) }
        end
        check.update!(attempts: 0, read_accession: nil) if tried.any?(&:success?)
        tried.find(&:failure?)
      end

      def to_read?(asset, check)
        latest = CompanyReport.where(asset: asset).newest_first.first
        latest.present? && check.read_accession != latest.accession && check.attempts < ATTEMPTS
      end
    end
  end
end
