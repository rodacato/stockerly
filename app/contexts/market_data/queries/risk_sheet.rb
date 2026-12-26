module MarketData
  module Queries
    # Public read API: what can go wrong with an asset, and who says so. `state` names why there
    # is nothing to show: a missing sheet is said, never filled.
    class RiskSheet
      STALE_AFTER = 7.days

      # `report` is the one nobody has summarised yet, if there is any.
      Sheet = Data.define(:state, :risks, :report, :unchecked_since)
      Risk = Data.define(:key, :title, :summary, :fresh, :source, :on, :url, :quote, :reason_to_leave)

      def self.call(asset, held:)
        return Sheet.new(state: :crypto, risks: crypto, report: nil, unchecked_since: nil) if asset.asset_type_crypto?
        return none(:fund) unless asset.asset_type_stock?

        check = ReportCheck.find_by(asset: asset)
        return none(:not_listed) if asset.currency != "USD" || check&.listed == false

        latest = CompanyReport.where(asset: asset).newest_first.first
        return none(missing(held)) unless latest

        risks = AssetRisk.joins(:company_report).where(company_reports: { asset_id: asset.id }).includes(:company_report).order(fresh: :desc, id: :asc)
        Sheet.new(state: risks.any? ? :read : :unread, risks: risks.map { |risk| from_report(risk) },
                  report: (latest if check&.read_accession != latest.accession), unchecked_since: (check.checked_at if held && check&.checked_at&.before?(STALE_AFTER.ago)))
      end

      def self.missing(held)
        return :not_held unless held

        Gateways::SecEdgarGateway.contact ? :not_yet : :no_contact
      end

      def self.none(state) = Sheet.new(state: state, risks: [], report: nil, unchecked_since: nil)

      def self.crypto
        Domain::CryptoRisks::ALL.map do |key, from|
          Risk.new(key: key, title: I18n.t("market.riesgos.cripto.#{key}.titulo"), summary: I18n.t("market.riesgos.cripto.#{key}.detalle"), fresh: false,
                   source: I18n.t("market.riesgos.fuente.#{from[:source]}"), on: from[:on], url: from[:url],
                   quote: nil, reason_to_leave: Domain::CryptoRisks::REASONS_TO_LEAVE.include?(key))
        end
      end

      def self.from_report(risk)
        report = risk.company_report
        source = report.quarterly? ? I18n.t("market.riesgos.fuente.trimestral") : I18n.t("market.riesgos.fuente.anual")
        Risk.new(key: risk.id.to_s, title: risk.title, summary: risk.summary, fresh: risk.fresh, source: source, on: report.filed_on, url: report.url, quote: risk.quote, reason_to_leave: true)
      end

      private_class_method :none, :missing, :crypto, :from_report
    end
  end
end
