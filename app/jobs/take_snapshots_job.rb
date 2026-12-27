# Takes a daily portfolio snapshot for every portfolio.
# Runs once per day (configured in recurring.yml).
class TakeSnapshotsJob < ApplicationJob
  queue_as :default

  def perform
    Portfolio.includes(:user, :positions, positions: :asset).find_each do |portfolio|
      value_pending_days(portfolio)
      take_snapshot(portfolio)
    end
  end

  private

  # A price can arrive after the trade that needed it.
  def value_pending_days(portfolio)
    first = [ portfolio.trades.kept.minimum(:executed_at)&.to_date, portfolio.snapshots.where(outdated: true).minimum(:date) ].compact.min
    Trading::UseCases::RebuildSnapshots.call(portfolio: portfolio, from: first, to: Date.yesterday, pending_only: true) if first
  end

  # Snapshots are persisted in the user's preferred_currency so that the
  # dashboard and performance chart can read a single coherent unit. Summing
  # raw position#market_value across currencies (the pre-fix behavior) added
  # USD + MXN as if same unit and produced fiction for mixed portfolios.
  def take_snapshot(portfolio)
    currency = portfolio.user.preferred_currency

    snapshot = portfolio.snapshots.find_or_initialize_by(date: Date.current)
    return if snapshot.persisted? && !snapshot.outdated?

    snapshot.update!(currency: currency, total_value: portfolio.total_value(currency: currency), outdated: false)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    # Snapshot already taken for today — idempotent
  end
end
