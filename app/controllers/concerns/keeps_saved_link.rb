# A link sent from the browser before logging in waits in the session until he does. The session
# is a cookie of 4 KB, so what does not fit is left out, the quote first.
module KeepsSavedLink
  extend ActiveSupport::Concern

  ROOM = 2000

  private

  def keep_link(typed)
    room = ROOM
    session[:saved_link] = %w[url title quote].each_with_object({}) do |key, kept|
      text = key == "url" ? typed[key].to_s : typed[key].to_s.truncate_bytes(room, omission: "")
      next if text.blank? || text.bytesize > room

      kept[key] = text
      room -= text.bytesize
    end
  end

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
