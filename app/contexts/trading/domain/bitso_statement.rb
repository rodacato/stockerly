module Trading
  module Domain
    # The trades of Bitso's monthly statement, from the text of its PDF. One fixed
    # layout: a trade line it cannot read refuses the file, never skips the trade.
    class BitsoStatement
      TITLE = /Monthly Statement\s+Period:\s+[A-Z]+ - \d{4}/
      ENTRY = "Trade Entry".freeze
      TRADE = %r{\A\s*(?<month>\d\d)/(?<day>\d\d)/(?<year>\d{4})\s+Trade Entry\s+(?<side>buy|sell)\s+(?<symbol>[A-Z][A-Z.]*)\s+(?:\S.*?\s{2,})?(?<shares>[\d,]+(?:\.\d+)?)\s+\$(?<price>[\d,.]+)\s+-?\$(?<amount>[\d,.]+)\s+\$\s?(?<fee>--|[\d,.]+)\s*\z}
      LONGEST_LINE = 500
      CENT = BigDecimal("0.01")

      Trade = Data.define(:on, :side, :symbol, :shares, :price, :amount, :fee, :number)

      def self.kind = :trades
      def self.matches?(text) = text.match?(TITLE)

      def self.trades(text)
        counted = Hash.new(0)
        text.each_line(chomp: true).select { |line| line.include?(ENTRY) }.map do |line|
          read = (line.match(TRADE) if line.size <= LONGEST_LINE) || raise(StatementFormats::Unreadable)
          on = Date.new(read[:year].to_i, read[:month].to_i, read[:day].to_i)
          from(read, on, counted[[ on, read[:symbol] ]] += 1)
        end
      rescue Date::Error, Regexp::TimeoutError
        raise StatementFormats::Unreadable
      end

      def self.from(read, on, number)
        shares, price, amount, fee = read.values_at(:shares, :price, :amount, :fee).map { |text| text.delete(",").to_d }
        raise StatementFormats::Unreadable unless shares.positive? && price.positive? && ((shares * price) - amount).abs <= (shares * CENT / 2) + CENT

        Trade.new(on: on, side: read[:side], symbol: read[:symbol], shares: shares, price: price, amount: amount, fee: fee, number: number)
      end
      private_class_method :from
    end
  end
end
