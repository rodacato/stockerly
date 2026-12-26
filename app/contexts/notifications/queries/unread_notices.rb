module Notifications
  module Queries
    # Public read API: the titles of what the app noticed in the last day and he has not read. The
    # summary tells reached exit prices, CETES and the reports of what he holds in its own words,
    # so `told` names the earnings events it already carries.
    class UnreadNotices
      WINDOW = 24.hours
      LISTED = 3

      def self.call(user:, told:)
        notices = user.notifications
        notices.unread.where(created_at: WINDOW.ago..).in_order_of(:notification_type, %w[alert_triggered system earnings_reminder])
               .where("notifiable_type IS DISTINCT FROM 'ExitPrice'")
               .where.not(id: notices.where(notifiable_type: "EarningsEvent", notifiable_id: told).select(:id)).recent.limit(LISTED).pluck(:title)
      end
    end
  end
end
