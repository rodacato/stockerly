module MarketData
  module Domain
    # There is no company behind a crypto, so no report: what can go wrong is the same for all,
    # written once by a person, each one with who says it and since when.
    module CryptoRisks
      LAW = { source: "ley", on: Date.new(2018, 3, 9), url: "https://dof.gob.mx/nota_detalle.php?codigo=5515623&fecha=09/03/2018" }.freeze
      CUSTODY = { source: "custodia", on: Date.new(2025, 12, 12),
                  url: "https://www.investor.gov/introduction-investing/general-resources/news-alerts/alerts-bulletins/investor-bulletins/crypto-asset-custody-basics-retail-investors-investor-bulletin-0" }.freeze

      # The others are true every day, or come too late to leave.
      REASONS_TO_LEAVE = %w[volatil plataforma].freeze

      ALL = { "volatil" => LAW, "sin_respaldo" => LAW, "plataforma" => CUSTODY, "irreversible" => LAW, "claves" => CUSTODY }.freeze
    end
  end
end
