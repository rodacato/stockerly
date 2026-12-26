# Something he read about an asset and wanted at hand when he decides. Nothing here is fetched.
class SavedLink < ApplicationRecord
  LONGEST = { url: 2000, title: 300, quote: 1000 }.freeze

  belongs_to :portfolio
  belongs_to :asset

  # Only the web: a javascript: address would run in his session when he opens it.
  def self.web?(url)
    uri = URI.parse(url.to_s)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  validates :url, length: { maximum: LONGEST[:url] }
  validate { errors.add(:url, :invalid) unless self.class.web?(url) }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def name = title.presence || host
  def host = URI.parse(url).host.delete_prefix("www.")
end
