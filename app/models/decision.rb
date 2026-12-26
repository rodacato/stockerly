class Decision < ApplicationRecord
  belongs_to :portfolio
  belongs_to :asset
  belongs_to :replaces, class_name: "Decision", optional: true

  enum :kind, { keep: "keep", buy: "buy", sell: "sell", exit_removed: "exit_removed" }, validate: true

  validates :reason, presence: true, unless: :exit_removed?

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
