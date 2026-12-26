# A report a company filed with the SEC, with the part where it states its own risks.
class CompanyReport < ApplicationRecord
  ANNUAL = "10-K".freeze
  QUARTERLY = "10-Q".freeze

  belongs_to :asset
  has_many :risks, class_name: "AssetRisk", dependent: :destroy

  validates :form, inclusion: { in: [ ANNUAL, QUARTERLY ] }
  validates :accession, presence: true, uniqueness: { scope: :asset_id }
  validates :url, :filed_on, presence: true

  scope :newest_first, -> { order(filed_on: :desc, id: :desc) }

  def quarterly? = form == QUARTERLY
end
