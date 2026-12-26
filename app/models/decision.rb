class Decision < ApplicationRecord
  PARTS = { "all" => 1, "half" => 0.5, "quarter" => 0.25 }.freeze
  WAITS = %w[7 14 30].freeze
  REVIEW_AFTER = 3.months

  belongs_to :portfolio
  belongs_to :asset
  belongs_to :replaces, class_name: "Decision", optional: true

  enum :kind, { keep: "keep", buy: "buy", sell: "sell", wait: "wait", buy_dropped: "buy_dropped", exit_removed: "exit_removed" }, validate: true

  validates :reason, presence: true, unless: -> { exit_removed? || buy_dropped? }
  validates :part, inclusion: { in: PARTS.keys }, if: :sell?
  validates :amount, numericality: { greater_than: 0 }, if: :buy?

  scope :settled, -> { where.not(settled_at: nil) }
  # Selling everything ends the holding: what was said about it does not pass to the next one. An
  # answer ends when the sale is recorded; a purchase, if that holding bought or sold after it.
  LAST_SALE = Trade.kept.sells.where("trades.position_id = positions.id").select("MAX(trades.executed_at)")
  LAST_BUY = Trade.kept.buys.where("trades.position_id = positions.id").select("MAX(trades.executed_at)")
  SETTLED_DAY = "date_trunc('day', decisions.settled_at AT TIME ZONE 'UTC' AT TIME ZONE '#{LocalDay::ZONE}')".freeze
  UPLOAD_WINDOW = 10.days
  scope :except_ended, ->(ending) {
    where.not(Position.closed.where("positions.portfolio_id = decisions.portfolio_id AND positions.asset_id = decisions.asset_id").where(ending).arel.exists)
  }
  scope :live_keeps, -> { keep.except_ended("positions.closed_at > decisions.created_at") }
  scope :live_purchases, -> {
    buy.settled.except_ended("(#{LAST_SALE.to_sql}) > decisions.settled_at").except_ended("(#{LAST_BUY.to_sql}) >= #{SETTLED_DAY}")
  }
  # What he answered about something he holds; a purchase is its own matter and never replaces one.
  scope :answers, -> { where(kind: %i[keep sell wait]).except_ended("positions.closed_at > decisions.created_at") }
  # Why he has it: the last keep, or a purchase he made. Waiting has a reason of its own.
  scope :reasons, -> { where(id: live_keeps).or(where(id: live_purchases)) }
  # What else would make him leave: only another keep, or a purchase that brought its own, rewrites it.
  scope :words, -> { where(id: live_keeps).or(where(id: live_purchases.where.not(exit_note: nil))) }
  scope :open_purchases, -> { buy.where(settled_at: nil).where.not(id: unscoped.buy_dropped.where.not(replaces_id: nil).select(:replaces_id)) }
  # What he did or chose to leave as it was; a plan he never made has no result to look at.
  scope :reviewable, -> { where(kind: %i[keep wait]).or(where(kind: %i[buy sell]).settled) }
  scope :due_for_review, -> { reviewable.where(reviewed_at: nil, created_at: ..REVIEW_AFTER.ago) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :latest_per_asset, -> { select("DISTINCT ON (decisions.asset_id) decisions.*").order(:asset_id, created_at: :desc, id: :desc) }

  def agreed_sale? = sell? && settled_at.nil?
  def settled_sale? = sell? && settled_at.present? && !uploaded?
  def reviewable? = keep? || wait? || ((buy? || sell?) && settled_at.present?)
  def due_for_review? = reviewable? && reviewed_at.nil? && created_at <= REVIEW_AFTER.ago
  def sold_all? = part == "all" && settled_sale?

  private

  # Dated since the day he decided, or saved after it with a date close enough to be this sale.
  def uploaded?
    day = LocalDay.of(created_at).beginning_of_day
    sales = portfolio.trades.kept.sells.where(asset_id: asset_id)
    sales.where(executed_at: day..).or(sales.where(created_at: created_at.., executed_at: (day - UPLOAD_WINDOW)..)).exists?
  end
end
