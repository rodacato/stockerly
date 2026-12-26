class Trade < ApplicationRecord
  belongs_to :portfolio
  belongs_to :asset
  belongs_to :position, optional: true

  enum :side, { buy: 0, sell: 1 }

  validates :shares,          presence: true, numericality: { greater_than: 0 }
  validates :price_per_share, presence: true, numericality: { greater_than: 0 }
  validates :total_amount,    presence: true
  validates :executed_at,     presence: true

  before_validation :calculate_total_amount, on: :create

  scope :buys,  -> { where(side: :buy) }
  scope :sells, -> { where(side: :sell) }
  scope :recent, -> { order(executed_at: :desc) }
  scope :kept, -> { where(discarded_at: nil) }
  scope :discarded, -> { where.not(discarded_at: nil) }

  # A mistake stays fixable for this long after it is saved: an old trade can be uploaded today.
  MODIFICATION_WINDOW = 30.days

  def editable? = !discarded? && !past_modification_window?
  def past_modification_window? = [ executed_at, created_at ].max < MODIFICATION_WINDOW.ago

  def discarded?
    discarded_at.present?
  end

  def discard!
    update!(discarded_at: Time.current)
  end

  private

  def calculate_total_amount
    self.total_amount = (shares || 0) * (price_per_share || 0)
  end
end
