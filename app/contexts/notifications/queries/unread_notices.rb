module Notifications
  module Queries
    # Public read API: the titles of what a rule or the instance told him in the last day and he
    # has not read. A reached exit price is told by Hoy itself.
    class UnreadNotices
      WINDOW = 24.hours
      LISTED = 3

      def self.call(user:)
        user.notifications.unread.where(notification_type: %i[alert_triggered system], created_at: WINDOW.ago..)
            .where("notifiable_type IS DISTINCT FROM 'ExitPrice'").recent.limit(LISTED).pluck(:title)
      end
    end
  end
end
