module MarketData
  module Handlers
    # Replaces a company's sheet. A risk is kept only over a report that holds its quote, and is
    # new when a quarterly report brings it or last year's annual one did not have it.
    class StoreRisks
      def self.call(event)
        reports = CompanyReport.where(asset_id: event.asset_id).newest_first.to_a
        return if reports.empty?

        check = ReportCheck.find_or_create_by!(asset_id: event.asset_id)
        check.update!(attempts: check.attempts + 1)
        kept = event.risks.filter_map { |risk| placed(risk.symbolize_keys, reports) }
        return if kept.empty?

        AssetRisk.transaction do
          AssetRisk.where(company_report: reports).destroy_all
          kept.each { |report, risk| report.risks.create!(risk) }
          check.update!(read_accession: reports.first.accession)
        end
      end

      def self.placed(risk, reports)
        report = reports.find { |candidate| candidate.risk_text.include?(risk[:quote]) }
        return unless report

        before = reports.select { |other| !other.quarterly? && other.filed_on < report.filed_on }
        fresh = before.any? && before.none? { |other| other.risk_text.include?(risk[:quote]) }
        [ report, risk.slice(:title, :summary, :quote).merge(fresh: fresh) ]
      end
      private_class_method :placed
    end
  end
end
