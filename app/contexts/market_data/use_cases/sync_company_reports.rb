module MarketData
  module UseCases
    # Looks for a company's new reports and keeps the part about its risks.
    # stockerly:allow(use-cases) SyncCompanyReportsJob matches its Failure inside a select block
    class SyncCompanyReports < ApplicationUseCase
      def call(asset:, gateway: Gateways::SecEdgarGateway.new)
        check = ReportCheck.find_or_create_by!(asset: asset)
        filed = gateway.cik_of(asset.symbol).bind { |cik| gateway.reports_of(cik) }
        check.update!(checked_at: Time.current, listed: false) if filed in Dry::Monads::Failure[ :not_listed, _ ]
        return filed if filed.failure?

        failed = store(asset, check, filed.value!, gateway)
        check.update!(checked_at: Time.current, listed: true) if failed.nil?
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
    end
  end
end
