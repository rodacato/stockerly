require "csv"

module Trading
  module Domain
    # Raw CSV text -> the row hashes ImportTrades validates. Shared by the rake
    # task and the controller so the accepted shape is stated once.
    #
    # Unknown columns are dropped rather than rejected: a broker export carries
    # its own provenance (cusip, settle date, the source file) and none of it is
    # the importer's business.
    class CsvRows < SimpleUseCase
      BOM = "\uFEFF".freeze
      KEYS = %i[asset_symbol side shares price_per_share fee currency executed_at external_id net_amount fx_rate_at_execution splits_applied].freeze

      MissingHeader = Class.new(StandardError)
      # currency belongs here because the contract requires it: without the
      # column every row fails validation individually, so a fifty-row file
      # answers a missing header with fifty copies of the same error.
      REQUIRED = %i[asset_symbol side shares price_per_share currency executed_at].freeze

      def call(text:)
        table = CSV.parse(text.to_s.delete_prefix(BOM), headers: true)
        raise MissingHeader, missing_message(table.headers) unless required_present?(table.headers)

        # Numbered as he sees them in the file, where the header is the first.
        rows = table.each.with_index(2).map { |row, number| [ row.to_h.symbolize_keys.slice(*KEYS), number ] }
        rows.reject { |row, _| row.values.all?(&:blank?) }.map { |row, number| row.merge(line: number) }
      rescue CSV::MalformedCSVError => e
        raise MissingHeader, e.message
      end

      private

      def required_present?(headers)
        REQUIRED.all? { |key| headers.include?(key.to_s) }
      end

      def missing_message(headers)
        missing = REQUIRED.reject { |key| headers.to_a.include?(key.to_s) }
        "Faltan columnas: #{missing.join(', ')}"
      end
    end
  end
end
