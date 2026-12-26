# How much prices rose in the twelve months to `month`, as Banxico publishes it.
class InflationReading < ApplicationRecord
  validates :month, presence: true, uniqueness: true
  validates :annual_rate, presence: true, numericality: true
end
