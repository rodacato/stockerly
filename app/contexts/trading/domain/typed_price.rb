module Trading
  module Domain
    # A price as a person types it: "1,250.50", "$90", "90,5". nil when it is not
    # one, or when it does not fit where it will be stored.
    class TypedPrice
      GROUPED = /\A[1-9]\d{0,2}(,\d{3})+(\.\d+)?\z/
      PLAIN = /\A\d+([.,]\d+)?\z/
      LIMIT = 10_000_000_000

      def self.parse(text, scale: 4)
        typed = text.to_s.gsub(/usd|mxn|\$|\s/i, "")
        number = typed.delete(",") if typed.match?(GROUPED)
        number ||= typed.tr(",", ".") if typed.match?(PLAIN)
        value = number&.to_d&.round(scale)

        value if value && value < LIMIT
      end
    end
  end
end
