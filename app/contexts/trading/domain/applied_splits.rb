module Trading
  module Domain
    # The splits a trade's figures already carry, as one cell: "2026-06-01 1:10; …".
    # An importer that records them never applies them a second time.
    class AppliedSplits
      ONE = /(\d{4}-\d{2}-\d{2}) ([1-9]\d{0,5}):([1-9]\d{0,5})/
      FORMAT = /\A#{ONE}(; #{ONE})*\z/

      def self.dump(splits) = splits.map { |split| "#{split.ex_date.iso8601} #{split.ratio_from}:#{split.ratio_to}" }.join("; ").presence

      def self.parse(text)
        text.to_s.scan(ONE).map { |date, from, to| { ex_date: Date.iso8601(date), ratio_from: from.to_i, ratio_to: to.to_i } }
      end

      # A split a trade already carries came after it, and is not in the future.
      def self.valid?(text, after: nil)
        text.match?(FORMAT) && parse(text).all? { |split| split[:ex_date] <= LocalDay.today && (after.nil? || split[:ex_date] > after) }
      rescue Date::Error
        false
      end
    end
  end
end
