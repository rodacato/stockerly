module Trading
  module Domain
    # The documents Stockerly can read, one adapter each (ADR-034). An adapter answers
    # `matches?(text)`, its `kind`, and `trades(text)` or `savings(text)`.
    module StatementFormats
      # One line it cannot read refuses the whole document: a missing movement would be silent.
      Unreadable = Class.new(StandardError)

      ALL = [ BitsoStatement, CetesdirectoStatement ].freeze

      def self.of(text) = ALL.find { |format| format.matches?(text) }
    end
  end
end
