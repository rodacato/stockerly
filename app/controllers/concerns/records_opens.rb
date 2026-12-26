module RecordsOpens
  extend ActiveSupport::Concern

  included { after_action :record_open }

  private

  def record_open
    return unless response.successful? && request.format.html?
    return if turbo_frame_request? || request.headers["X-Sec-Purpose"] == "prefetch"

    Usage.opened(request.path)
  end
end
