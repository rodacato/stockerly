module Trading
  module Domain
    # A price as a person types it: "1,250.50", "$90", "90,5". nil when it is not one.
    class TypedPrice
      NUMBER = /\A\d{1,3}(,\d{3})+(\.\d+)?\z|\A\d+([.,]\d+)?\z/

      def self.parse(text)
        typed = text.to_s.gsub(/usd|mxn|\$|\s/i, "")
        return nil unless typed.match?(NUMBER)

        (typed.match?(/,\d{3}(?!\d)/) ? typed.delete(",") : typed.tr(",", ".")).to_d
      end
    end
  end
end
