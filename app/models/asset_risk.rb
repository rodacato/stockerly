# One thing that can go wrong with a company, held up by a sentence of its own report.
class AssetRisk < ApplicationRecord
  belongs_to :company_report

  validates :title, :summary, :quote, presence: true
end
