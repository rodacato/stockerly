module MarketData
  module Queries
    # Public read API: the last published yearly inflation, or nil when it is too old to
    # stand for today's.
    class AnnualInflation
      STILL_CURRENT = 3.months

      def self.call(today: LocalDay.today)
        reading = InflationReading.where(month: (today - STILL_CURRENT).beginning_of_month..).order(:month).last
        reading && { rate: reading.annual_rate, month: reading.month }
      end
    end
  end
end
