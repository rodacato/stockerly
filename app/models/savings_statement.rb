# What a provider said there was at the end of a month (ADR-034). Never edited: loading the
# month again replaces it.
class SavingsStatement < ApplicationRecord
  belongs_to :portfolio
  has_many :lots, class_name: "SavingsLot", dependent: :destroy

  validates :provider, :period_start, :period_end, presence: true
  validates :period_end, uniqueness: { scope: %i[portfolio_id provider] }

  # What the money earned in the month, before what he put in or took out.
  def earned = closing_total - opening_total - deposited + withdrawn
end
