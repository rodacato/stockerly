# The one summary of the day, for whoever asked for it, so opening the app is optional. It says
# what Hoy would say, in Hoy's own words; a calm day is a message too. On Sundays it is the week's.
# It goes to the phone, or by email when no phone gets it: never both.
class SendDailyBriefJob < ApplicationJob
  include SyncLogging

  queue_as :default

  BODY_LIMIT = 200

  def perform
    sent = eligible_users.sum { |user| deliver(user) }

    log_sync_success("Daily Brief", message: "#{sent} summary(ies) sent")
  rescue StandardError => e
    log_sync_failure("Daily Brief", e.message)
    raise
  end

  private

  def eligible_users
    User.joins(:alert_preference).includes(:alert_preference).merge(AlertPreference.where(daily_push: true).or(AlertPreference.where(email_digest: true)))
  end

  def deliver(user)
    today = Trading::UseCases::LoadToday.call(user: user)
    preference = user.alert_preference
    summary = summary_of(user, today)
    return 0 if summary[:lines].empty?
    return 0 unless preference.claim_brief(LocalDay.today)

    sent = false
    begin
      sent = by_phone?(user, summary) || by_email?(user, summary)
    ensure
      preference.release_brief unless sent
    end
    sent ? 1 : 0
  end

  def summary_of(user, today)
    helpers = ApplicationController.helpers
    notices = Notifications::Queries::UnreadNotices.call(user: user, told: reports_of_his(user))
    return { title: I18n.t("today.semana.avisos"), lines: notices, path: "/notifications" } if today[:state].in?(%i[empty sold_out])
    return { title: helpers.today_title(today), lines: helpers.today_lines(today, notices), path: "/dashboard" } unless LocalDay.today.sunday?

    { title: I18n.t("today.semana.titulo"), lines: helpers.week_lines(today, Trading::UseCases::LoadWeekLesson.call(user: user), notices), path: "/holdings" }
  end

  def reports_of_his(user)
    EarningsEvent.where(asset_id: user.portfolio&.open_positions&.select(:asset_id)).select(:id)
  end

  def by_phone?(user, summary)
    return false unless user.alert_preference.daily_push

    Notifications::UseCases::PushDailyBrief.call(user: user, title: summary[:title], body: summary[:lines].join(" · ").truncate(BODY_LIMIT), path: summary[:path]).positive?
  end

  def by_email?(user, summary)
    return false unless user.alert_preference.email_digest

    # Now, not later: a queued message would leave his figures in the jobs table and the log.
    AlertMailer.summary(user, summary[:title], summary[:lines]).deliver_now
    true
  end
end
