module Trading
  module Domain
    # What a month of savings gives back, and on which day.
    class SavingsCalendar
      FACE_VALUE = { "CETES" => 10 }.freeze

      Maturity = Data.define(:on, :issuers, :amount, :exact)

      def initialize(month)
        @month = month
      end

      def ahead(from: LocalDay.today) = days.select { |maturity| maturity.on >= from }
      def behind(to: LocalDay.today) = days.select { |maturity| maturity.on < to }

      private

      def days
        @days ||= @month.lots.select(&:matures_on).group_by(&:matures_on).sort.map do |on, lots|
          Maturity.new(on: on, issuers: lots.map(&:issuer).uniq, amount: lots.sum { |lot| pays(lot) }, exact: lots.all? { |lot| FACE_VALUE.key?(lot.issuer) })
        end
      end

      # A CETES pays its face value. What an inflation-linked bond will pay is not known yet:
      # what it was worth is the closest figure.
      def pays(lot) = FACE_VALUE.key?(lot.issuer) ? lot.titles * FACE_VALUE[lot.issuer] : lot.value
    end
  end
end
