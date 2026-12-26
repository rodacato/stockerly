# A link sent from the browser before logging in waits in the session until he does. The session
# is a cookie of 4 KB, so what does not fit is left out, the quote first.
module KeepsSavedLink
  extend ActiveSupport::Concern

  ROOM = 1800

  private

  def keep_link(typed)
    room = ROOM
    session[:saved_link] = %w[url title quote].each_with_object({}) do |key, kept|
      text = typed[key].to_s
      text = text.chop until key == "url" || text.empty? || weight(text) <= room
      next if text.blank? || weight(text) > room

      kept[key] = text
      room -= weight(text)
    end
  end

  # What it takes inside the cookie, where some characters are written with several.
  def weight(text) = text.to_json.bytesize

  def reset_session_keeping_link
    link = session[:saved_link]
    reset_session
    session[:saved_link] = link if link
  end

  def after_login_path
    link = session.delete(:saved_link)
    link.present? ? new_saved_link_path(link.slice("url", "title", "quote")) : dashboard_path
  end
end
