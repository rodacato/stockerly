class Decision < ApplicationRecord
  PARTS = { "all" => 1, "half" => 0.5, "quarter" => 0.25 }.freeze

  belongs_to :portfolio
  belongs_to :asset
  belongs_to :replaces, class_name: "Decision", optional: true

  enum :kind, { keep: "keep", buy: "buy", sell: "sell", exit_removed: "exit_removed" }, validate: true

  validates :reason, presence: true, unless: :exit_removed?
  validates :part, inclusion: { in: PARTS.keys }, if: :sell?
  validates :amount, numericality: { greater_than: 0 }, if: :buy?

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
