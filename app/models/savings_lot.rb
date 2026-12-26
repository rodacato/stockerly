class SavingsLot < ApplicationRecord
  belongs_to :savings_statement

  validates :issuer, :series, presence: true

  scope :maturing, -> { where.not(matures_on: nil).order(:matures_on, :id) }
end
