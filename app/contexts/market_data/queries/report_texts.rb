module MarketData
  module Queries
    # Public read API: what a company states about its own risks, newest report first.
    class ReportTexts
      def self.call(asset_id:)
        asset = Asset.find_by(id: asset_id)
        return nil unless asset

        reports = CompanyReport.where(asset: asset).newest_first.where.not(risk_text: "").to_a
        last_annual = reports.index { |report| !report.quarterly? }
        { name: asset.name, reports: reports.first(last_annual ? last_annual + 1 : reports.size).map { |report| { form: report.form, filed_on: report.filed_on, text: report.risk_text } } }
      end
    end
  end
end
