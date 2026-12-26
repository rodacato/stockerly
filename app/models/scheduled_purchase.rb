# A purchase he left on automatic at his provider, every week or every month.
class ScheduledPurchase < ApplicationRecord
  ISSUERS = %w[CETES UDIBONO BONDDIA].freeze

  belongs_to :portfolio
  has_many :charges, class_name: "ScheduledCharge", dependent: :destroy

  validates :issuer, inclusion: { in: ISSUERS }
  validates :amount, numericality: { greater_than: 0, less_than: 10_000_000 }
  validates :weekday, inclusion: { in: 1..5 }, if: -> { month_day.nil? }
  validates :month_day, inclusion: { in: 1..31 }, if: -> { weekday.nil? }

  # A month without that day charges on its last one.
  def due_in(range)
    range.select { |date| weekday ? date.wday == weekday : date.day == [ month_day, date.end_of_month.day ].min }
  end
end
