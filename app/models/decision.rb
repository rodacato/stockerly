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

  scope :settled, -> { where.not(settled_at: nil) }
  # What he answered about something he holds; a purchase is its own matter and never replaces one.
  scope :answers, -> { where(kind: %i[keep sell wait]) }
  # Why he has it: the last keep, or a purchase he made. Waiting has a reason of its own.
  scope :reasons, -> { keep.or(buy.settled) }
  # What else would make him leave: only another keep, or a purchase that brought its own, rewrites it.
  scope :words, -> { keep.or(buy.settled.where.not(exit_note: nil)) }
  scope :open_purchases, -> { buy.where(settled_at: nil).where.not(id: unscoped.buy_dropped.where.not(replaces_id: nil).select(:replaces_id)) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :latest_per_asset, -> { select("DISTINCT ON (decisions.asset_id) decisions.*").order(:asset_id, created_at: :desc, id: :desc) }

  def agreed_sale? = sell? && settled_at.nil?
  def settled_sale? = sell? && settled_at.present? && !uploaded?
  def sold_all? = part == "all" && settled_sale?

  private

  def uploaded? = portfolio.trades.kept.sells.exists?(asset_id: asset_id, executed_at: LocalDay.of(created_at).beginning_of_day..)
end
