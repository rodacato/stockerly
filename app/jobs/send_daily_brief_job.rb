# R7: the morning summary pushed to the phone for whoever asked for it, so
# opening the app is optional. It says what Hoy would say, in Hoy's own words;
# a calm day is a message too.
class SendDailyBriefJob < ApplicationJob
  include SyncLogging

  queue_as :default

  BODY_LIMIT = 140

  def perform
    sent = eligible_users.sum { |user| deliver(user) }

    log_sync_success("Daily Brief", message: "#{sent} install(s) reached")
  rescue StandardError => e
    log_sync_failure("Daily Brief", e.message)
    raise
  end

  private

  def eligible_users
    User.joins(:alert_preference).where(alert_preferences: { daily_push: true }).joins(:push_subscriptions).distinct
  end

  def deliver(user)
    today = Trading::UseCases::LoadToday.call(user: user)
    return 0 if today[:state].in?(%i[empty sold_out])

    helpers = ApplicationController.helpers
    Notifications::UseCases::PushDailyBrief.call(user: user, title: helpers.today_title(today), body: helpers.today_brief(today).truncate(BODY_LIMIT))
  end
end
