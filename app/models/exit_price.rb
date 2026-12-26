class ExitPrice < ApplicationRecord
  belongs_to :portfolio
  belongs_to :asset

  enum :side, { below: "below", above: "above" }, validate: true

  validates :price, numericality: { greater_than: 0 }
  validates :side, uniqueness: { scope: %i[portfolio_id asset_id] }

  before_validation(on: :create) { self.set_at ||= Time.current }
end
