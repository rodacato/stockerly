class DividendPayment < ApplicationRecord
  belongs_to :portfolio
  belongs_to :dividend

  validates :shares_held,   presence: true, numericality: { greater_than: 0 }
  validates :total_amount,  presence: true

  scope :recent, -> { joins(:dividend).order(Arel.sql("COALESCE(dividends.pay_date, dividends.ex_date) DESC"), id: :desc) }

  # Not every source says when it was paid.
  def on = dividend.pay_date || dividend.ex_date

  # Derived rather than stored: the money lands on the dividend's pay_date, and
  # a received_at column that nothing wrote made every payment look projected
  # forever (#305).
  def received?
    dividend.pay_date.present? && dividend.pay_date <= Date.current
  end
end
