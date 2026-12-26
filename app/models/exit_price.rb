class ExitPrice < ApplicationRecord
  MEMORY = %w[side price set_at crossed_at crossed_price snoozed_until].freeze

  belongs_to :portfolio
  belongs_to :asset

  enum :side, { below: "below", above: "above" }, validate: true

  validates :price, numericality: { greater_than: 0 }
  validates :side, uniqueness: { scope: %i[portfolio_id asset_id] }

  scope :waiting, -> { where(crossed_at: nil) }
  scope :crossed, -> { where.not(crossed_at: nil) }

  before_validation(on: :create) { self.set_at ||= Time.current }

  def pending? = crossed_at.present? && (snoozed_until.nil? || snoozed_until <= LocalDay.today)
  def snoozed? = crossed_at.present? && !pending?

  def reached_by?(current) = below? ? current <= price : current >= price

  # Locked, so two syncs at once record one crossing.
  def cross!(current)
    with_lock do
      next false if crossed_at || !reached_by?(current)

      update!(crossed_at: Time.current, crossed_price: current)
    end
  end

  def move_to!(new_price)
    update!(price: new_price, set_at: Time.current, crossed_at: nil, crossed_price: nil, snoozed_until: nil)
  end

  # Before the split was known, the post-split price looked like a crossing.
  def rescale(ratio, ex_date)
    self.price = price / ratio
    assign_attributes(crossed_at: nil, crossed_price: nil, snoozed_until: nil) if crossed_at && crossed_at >= ex_date && !reached_by?(crossed_price)
    self
  end
end
