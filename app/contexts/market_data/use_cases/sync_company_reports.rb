module MarketData
  module UseCases
    # Looks for a company's new reports and keeps the part about its risks. Says so while the
    # last ones have not been read, a few times and no more: each reading costs the owner money.
    class SyncCompanyReports < ApplicationUseCase
      ATTEMPTS = 3

      def call(asset:, gateway: Gateways::SecEdgarGateway.new)
        check = ReportCheck.find_or_create_by!(asset: asset)
        filed = reports(asset, check, gateway)
        return filed if filed.failure?

        fresh = yield store(asset, filed.value!, gateway)
        check.update!(checked_at: Time.current, listed: true, **(fresh.positive? ? { attempts: 0 } : {}))
        publish(Events::ReportsFiled.new(asset_id: asset.id)) if to_read?(asset, check)
        Success(fresh)
      end

      private

      def reports(asset, check, gateway)
        found = gateway.cik_of(asset.symbol)
        check.update!(checked_at: Time.current, listed: false) if found in Dry::Monads::Failure[ :not_listed, _ ]
        found.bind { |cik| gateway.reports_of(cik) }
      end

      def store(asset, filed, gateway)
        known = CompanyReport.where(asset: asset).pluck(:accession)
        fresh = filed.reject { |report| known.include?(report[:accession]) }

        fresh.each do |report|
          html = yield gateway.document(report[:url])
          CompanyReport.create!(asset: asset, risk_text: Domain::RiskSection.call(html), **report)
        end
        Success(fresh.size)
      end

      def to_read?(asset, check)
        latest = CompanyReport.where(asset: asset).newest_first.first
        latest.present? && check.read_accession != latest.accession && check.attempts < ATTEMPTS
      end
    end
  end
end
