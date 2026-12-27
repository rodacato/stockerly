class PortfolioSnapshot < ApplicationRecord
  belongs_to :portfolio

  validates :date,           presence: true, uniqueness: { scope: :portfolio_id }
  validates :total_value,    presence: true
  validates :currency,       presence: true

  # A trade of that day or before changed after it was valued, and it was not valued again.
  scope :current, -> { where(outdated: false) }
  scope :recent, -> { order(date: :desc) }
end
