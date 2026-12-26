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
    create(:alert_preference, user: user, daily_push: daily_push)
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
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: "No has puesto precios de salida, así que no vigilo ninguno.", path: "/dashboard", tag: "daily-brief"))
    expect(SystemLog.where(task_name: "Daily Brief").last.error_message).to eq("1 install(s) reached")
  end

  it "carries what is worth a look, in the catalogue's words" do
    opt_in
    held = create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 70)
    create(:position, portfolio: portfolio, asset: held, shares: 100, avg_cost: 60, status: :open)
    create(:earnings_event, asset: held, report_date: 2.days.from_now.to_date)

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).to have_received(:call)
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: "6 nov: WALMEX presenta sus resultados"))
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
      .with(hash_including(title: "Hoy no tienes que hacer nada", body: "Mañana: Te cobran 500 MXN para CETES"))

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
    create(:exit_price, portfolio: portfolio, asset: Asset.sole, price: 75)
    Asset.sole.update!(price_updated_at: 20.days.ago)
    portfolio.scheduled_purchases.create!(issuer: "CETES", amount: 500, month_day: 3, created_at: 10.days.ago)
    described_class.perform_now
    expect(Notifications::Domain::WebPushDelivery).to have_received(:call).with(hash_including(title: "Tienes 1 cosa por contestar", body: include(I18n.t("today.show.revisa_broker").first(30))))
  end

  it "says nothing to someone with nothing tracked yet" do
    opt_in

    described_class.perform_now

    expect(Notifications::Domain::WebPushDelivery).not_to have_received(:call)
  end

  it "skips whoever did not ask, and whoever has no install" do
    hold
    create(:alert_preference, user: user, daily_push: true)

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
