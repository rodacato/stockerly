class Decision < ApplicationRecord
  PARTS = { "all" => 1, "half" => 0.5, "quarter" => 0.25 }.freeze
  WAITS = %w[7 14 30].freeze

  belongs_to :portfolio
  belongs_to :asset
  belongs_to :replaces, class_name: "Decision", optional: true

  enum :kind, { keep: "keep", buy: "buy", sell: "sell", wait: "wait", buy_dropped: "buy_dropped", exit_removed: "exit_removed" }, validate: true

  validates :reason, presence: true, unless: -> { exit_removed? || buy_dropped? }
  validates :part, inclusion: { in: PARTS.keys }, if: :sell?
  validates :amount, numericality: { greater_than: 0 }, if: :buy?

  scope :written, -> { where.not(kind: :exit_removed) }
  # Whose words on what would make him leave hold: the last keep, or a made purchase that brought its own.
  scope :words_owner, -> { keep.or(buy.where.not(settled_at: nil).where.not(exit_note: nil)) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :latest_per_asset, -> { written.select("DISTINCT ON (decisions.asset_id) decisions.*").order(:asset_id, created_at: :desc, id: :desc) }

  def agreed_sale? = sell? && settled_at.nil?
  def agreed_purchase? = buy? && settled_at.nil?
  def settled_purchase? = buy? && settled_at.present?
  def settled_sale? = sell? && settled_at.present?
end
