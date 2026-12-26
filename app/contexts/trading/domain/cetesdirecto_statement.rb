module Trading
  module Domain
    # A month of cetesdirecto's account statement, from the text of its PDF. It checks itself:
    # the lots must add up to the printed total, and every movement to the running balance.
    class CetesdirectoStatement
      PROVIDER = "cetesdirecto".freeze
      PERIOD = %r{Per[ií]odo del:\s+(\d\d/\d\d/\d{4}) al (\d\d/\d\d/\d{4})}
      LOT = /\A\s*(?<issuer>[A-Z][A-Z0-9]*)\s+(?<series>\S+)\s+(?<titles>[\d,]+)\s+\$(?<price>[\d,.]+)\s+\$(?<value>[\d,.]+)\s+[\d.]+%\s+\$[\d,.]+(?:\s+\d+)?\s+(?<rate>-?[\d.]+)%\s*\z/
      LOT_START = /\A\s*[A-Z][A-Z0-9]*\s+\S+\s+[\d,]+\s+\$/
      MOVEMENT = %r{\A\s*\d\d/\d\d/\d\d\s+(?<on>\d\d/\d\d/\d\d)\s+[A-Z]+\d+\s+(?<type>[A-Z]+)\s+(?<issuer>\S+)\s+(?<series>\S+)\s+(?<figures>.+)\z}
      MOVEMENT_START = %r{\A\s*\d\d/\d\d/\d\d\s+\d\d/\d\d/\d\d\s}
      MONEY = /-?[\d,]+\.\d\d(?!\d)/
      LONGEST_LINE = 500
      MOST_LOTS = 1_000

      def self.kind = :savings
      def self.matches?(text) = text.match?(/cetesdirecto/i) && text.match?(PERIOD) && text.match?(/Posici[oó]n final del per/)
      def self.savings(text) = new(text).savings

      def initialize(text)
        @text = text
      end

      def savings
        starts, ends = period
        refuse unless (ends - starts).between?(0, 31) && ends <= LocalDay.today
        lots = lots_of(section(/Posici[oó]n final del per/, /Posici[oó]n inicial del per/))
        closing = printed(/Total final:?\s+\$?\s*(-?[\d,.]+)/)
        cash = printed(/Total de efectivo:?\s+\$?\s*(-?[\d,.]+)/)
        refuse unless lots.sum { |lot| lot[:value] } + cash == closing

        { provider: PROVIDER, period_start: starts, period_end: ends, opening_total: printed(/Total inicial:?\s+\$?\s*(-?[\d,.]+)/),
          closing_total: closing, cash: cash, lots: lots, **money_moved }
      end

      private

      def refuse = raise(StatementFormats::Unreadable)
      def number(text) = text.delete(",").to_d
      def printed(pattern) = number(@text[pattern, 1] || refuse)
      def period = @text.match(PERIOD).captures.map { |day| Date.strptime(day, "%d/%m/%Y") }

      def section(from, to)
        start = @text.index(from) || refuse
        @text[start...(@text.index(to, start) || refuse)]
      end

      def lines(text, start) = text.each_line(chomp: true).select { |line| line.size <= LONGEST_LINE ? line.match?(start) : refuse }

      def lots_of(text)
        rows = lines(text, LOT_START)
        refuse if rows.size > MOST_LOTS

        rows.map do |line|
          read = line.match(LOT) || refuse
          { issuer: read[:issuer], series: read[:series], matures_on: maturity(read[:series]), titles: number(read[:titles]),
            price: number(read[:price]), value: number(read[:value]), rate: number(read[:rate]) }
        end
      end

      # A series is its maturity, YYMMDD. The daily fund's is a share class and never matures.
      def maturity(series) = (Date.strptime(series, "%y%m%d") if series.match?(/\A\d{6}\z/))

      def money_moved
        balance = printed(/Saldo inicial\s+(-?[\d,.]+)/)
        moved = lines(section(/Movimientos del per/, /Saldo final/), MOVEMENT_START).map do |line|
          read = line.match(MOVEMENT) || refuse
          out, into, left = read[:figures].scan(MONEY).last(3).map { |figure| number(figure) }
          refuse unless left && balance - out + into == left
          balance = left
          { type: read[:type], issuer: read[:issuer], series: read[:series], on: Date.strptime(read[:on], "%d/%m/%y"), out: out, into: into }
        end
        refuse unless balance == printed(/Saldo final\s+(-?[\d,.]+)/)

        summary(moved)
      end

      def summary(moved)
        by_type = moved.group_by { |move| move[:type] }
        { deposited: by_type.fetch("INGEFVO", []).sum(0.to_d) { |move| move[:into] },
          withdrawn: by_type.fetch("EGREFVO", []).sum(0.to_d) { |move| move[:out] },
          purchases: by_type.fetch("COMPRA", []).map { |move| { issuer: move[:issuer], series: move[:series], on: move[:on], amount: move[:out] } } }
      end
    end
  end
end
