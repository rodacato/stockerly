module Trading
  module Domain
    # What he answered about each doubtful row: save it too, correct his with it, or leave his alone.
    class ImportChoices
      def initialize(rows, lines, given)
        @pairs = rows.zip(lines)
        @given = given
      end

      def undecided = lines.select { |line| line.doubtful? && line.answers.exclude?(@given[line.key]) }

      def lines = @pairs.map(&:last)
      def added = @pairs.select { |_, line| !line.doubtful? || answered?(line, "both") }
      def corrected = @pairs.select { |_, line| answered?(line, "file") }

      private

      def answered?(line, answer) = line.doubtful? && @given[line.key] == answer
    end
  end
end
