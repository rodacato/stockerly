require "rails_helper"

RSpec.describe SendDailyBriefJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, preferred_currency: "MXN", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  # A real central-bank date inside the window would add an item to every peso holding.
  around { |example| travel_to(Time.zone.local(2026, 11, 4, 12)) { example.run } }

  before do
    allow(Notifications::Domain::WebPushDelivery).to receive(:call).and_return(true)
  end

  def opt_in(daily_push: true)
    create(:alert_preference, user: user, daily_push: daily_push, email_digest: false)
    create(:push_subscription, user: user)
  end

  def hold
    asset = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 70)
    create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 60, status: :open)
  end

  it "stays quiet for someone who sold everything" do
    opt_in
    position = create(:position, portfolio: portfolio, asset: create(:asset), shares: 0, status: :closed, closed_at: 1.day.ago)
    create(:trade, portfolio: portfolio, asset: position.asset, position: position)

    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).not_to have_received(:call)
  end

  it "pushes Hoy's own sentence to someone who asked, and a calm day is a message too" do
    opt_in
    hold

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: "No has puesto precios de salida, así que no vigilo ninguno. · Hoy no tengo el dato del mercado", path: "/dashboard", tag: "daily-brief"))
    expect(SystemLog.where(task_name: "Daily Brief").last.error_message).to eq("1 summary(ies) sent")
  end

  it "says how what he holds is doing, when it can be told" do
    opt_in
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 20)
    held = create(:asset, symbol: "ACME", currency: "USD", current_price: 15)
    position = create(:position, portfolio: portfolio, asset: held, shares: 10, avg_cost: 10)
    create(:trade, portfolio: portfolio, asset: held, position: position, side: :buy, shares: 10, price_per_share: 10, currency: "USD", fx_rate_at_execution: 20, executed_at: 2.months.ago)
    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: end_with("Vas ganando")))
  end

  it "carries what is worth a look, in the catalogue's words" do
    opt_in
    held = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 70)
    create(:position, portfolio: portfolio, asset: held, shares: 100, avg_cost: 60, status: :open)
    create(:earnings_event, asset: held, report_date: 2.days.from_now.to_date)

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: start_with("6 nov: WALMEX presenta sus resultados")))
  end

  it "does not call it a quiet day while an exit waits for an answer" do
    opt_in
    hold
    create(:exit_price, portfolio: portfolio, asset: Asset.sole, price: 75, crossed_at: 1.hour.ago, crossed_price: 74)

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Tienes 1 cosa por contestar", body: include("llegó a tu precio de salida")))
  end

  it "reaches someone who only has savings: a charge tomorrow, and the question afterwards" do
    opt_in
    portfolio.scheduled_purchases.create!(issuer: "CETES", amount: 500, month_day: 5)
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: start_with("Mañana: Te cobran 500 MXN para CETES")))

    travel_to(Time.zone.local(2026, 11, 6, 12))
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Tienes 1 cosa por contestar", body: include("¿Pasó el cargo de 500 MXN para CETES")))
  end

  it "tells what matured instead of a quiet day, and that an exit cannot be checked" do
    opt_in
    month = portfolio.savings_statements.create!(provider: "cetesdirecto", period_start: Date.new(2026, 10, 1), period_end: Date.new(2026, 10, 31), opening_total: 0, closing_total: 1000, cash: 0, deposited: 0, withdrawn: 0)
    month.lots.create!(issuer: "CETES", series: "261103", matures_on: Date.new(2026, 11, 3), titles: 100, price: 9.9, value: 990, rate: 7)
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: start_with("El 3 de noviembre te tocaba recibir 1,000 MXN")))

    hold
    user.alert_preference.release_brief
    create(:exit_price, portfolio: portfolio, asset: Asset.sole, price: 75)
    Asset.sole.update!(price_updated_at: 20.days.ago)
    portfolio.scheduled_purchases.create!(issuer: "CETES", amount: 500, month_day: 3, created_at: 10.days.ago)
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(title: "Tienes 1 cosa por contestar", body: include(I18n.t("today.show.revisa_broker").first(30))))
  end

  describe "at most one a day" do
    include ActiveJob::TestHelper

    def emails = perform_enqueued_jobs { described_class.perform_now }.then { ActionMailer::Base.deliveries }

    before { ActionMailer::Base.deliveries.clear }

    it "sends one however many times it runs, and again the next day" do
      opt_in
      hold
      2.times { described_class.perform_now }
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).once

      travel_to(1.day.from_now)
      described_class.perform_now
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).twice
    end

    it "goes by email only when no phone gets it" do
      create(:alert_preference, user: user, daily_push: true, email_digest: true)
      create(:push_subscription, user: user)
      hold
      expect(emails).to be_empty

      user.alert_preference.release_brief
      allow(Notifications::Domain::WebPushDelivery).to receive(:call).and_return(false)
      expect(emails.sole).to have_attributes(subject: "Hoy no tienes que hacer nada", to: [ user.email ])
      expect(emails.sole.text_part.body.to_s.force_encoding("UTF-8")).to include("no vigilo ninguno", "Hoy no tengo el dato del mercado")
    end

    it "goes by email when the push service cannot be reached" do
      create(:alert_preference, user: user, daily_push: true, email_digest: true)
      create(:push_subscription, user: user)
      hold
      allow(Notifications::Domain::WebPushDelivery).to receive(:call).and_call_original
      allow(Notifications::Domain::WebPushDelivery).to receive(:configured?).and_return(true)
      allow(WebPush).to receive(:payload_send).and_raise(Net::OpenTimeout)
      expect(emails.size).to eq(1)
      expect(emails.size).to eq(1)
    end

    it "tells what a rule noticed and he has not read" do
      opt_in
      hold
      create(:notification, user: user, title: "WALMEX cruzó 80", notification_type: :alert_triggered)
      create(:notification, user: user, title: "Ya la leí", notification_type: :alert_triggered, read: true)
      described_class.perform_now
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: start_with("WALMEX cruzó 80 · Hoy no")))
    end

    it "tells what he follows without holding it, and not twice what he holds" do
      opt_in
      watched = create(:earnings_event, asset: create(:asset, symbol: "NVDA"), report_date: 3.days.from_now.to_date)
      create(:notification, user: user, title: "NVDA reporta pronto", notification_type: :earnings_reminder, notifiable: watched)
      described_class.perform_now
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(title: "Tienes avisos sin leer", body: "NVDA reporta pronto"))

      user.alert_preference.release_brief
      create(:position, portfolio: portfolio, asset: watched.asset, shares: 1, avg_cost: 10, status: :open)
      described_class.perform_now
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: include("NVDA"))).twice
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: include("reporta pronto"))).once
    end

    it "puts what a rule noticed before the reminders" do
      opt_in
      hold
      create(:notification, user: user, title: "WALMEX cruzó 80", notification_type: :alert_triggered, created_at: 18.hours.ago)
      4.times { |i| create(:notification, user: user, title: "Reporta #{i}", notification_type: :earnings_reminder, created_at: 1.hour.ago) }
      described_class.perform_now
      expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(body: start_with("WALMEX cruzó 80 · Reporta")))
    end

    it "is tried again when nothing got through" do
      opt_in
      hold
      allow(Notifications::Domain::WebPushDelivery).to receive(:call).and_return(false)
      described_class.perform_now

      expect(user.alert_preference.reload.brief_sent_on).to be_nil
    end
  end

  it "says so instead of calm when every price is old" do
    opt_in
    hold
    Asset.sole.update!(price_updated_at: 20.days.ago)
    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(title: "No sé si hoy tienes algo por contestar"))
  end

  it "is the week's on Sunday: one thing his purchases show and what is coming" do
    opt_in
    hold
    create(:trade, portfolio: portfolio, asset: Asset.sole, position: Position.sole, side: :buy, shares: 100, price_per_share: 60, currency: "MXN", executed_at: 1.month.ago)
    travel_to(Time.zone.local(2026, 11, 8, 14))
    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(title: "Tu semana", path: "/holdings", body: include("Tu única inversión no tiene", "por qué")))
  end

  it "says nothing to someone with nothing tracked yet" do
    opt_in

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).not_to have_received(:call)
  end

  it "skips whoever did not ask, and whoever has no install" do
    hold
    create(:alert_preference, user: user, daily_push: true, email_digest: false)

    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).not_to have_received(:call)

    create(:push_subscription, user: user)
    user.alert_preference.update!(daily_push: false)
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).not_to have_received(:call)
  end

  it "logs the failure and re-raises" do
    opt_in
    allow(Trading::UseCases::LoadToday).to receive(:call).and_raise(StandardError, "boom")

    expect { described_class.perform_now }.to raise_error(StandardError, "boom")
    expect(SystemLog.where(task_name: "Daily Brief").last.severity).to eq("error")
  end
end
