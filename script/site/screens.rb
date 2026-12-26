# Takes the pictures of the README and of GitHub Pages from the running app, with invented
# companies and figures: bundle exec rspec script/site/screens.rb
require_relative "../../spec/rails_helper"

RSpec.describe "Pictures for the site", type: :system, js: true do
  let(:folder) { Rails.root.join("design/screens") }
  let(:user) { create(:user, full_name: "Ana", password: "password123", preferred_currency: "MXN", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  def company(symbol, name, price:, high:, low: nil, sector: "Technology", **rest)
    create(:asset, symbol: symbol, name: name, currency: "USD", current_price: price, price_updated_at: Time.current, sector: sector, **rest).tap do |asset|
      (1..250).each do |day|
        close = day == 200 ? high : day == 150 && low ? low : [ price * (1 + (0.05 * Math.sin(day / 9.0))), high ].min
        create(:asset_price_history, asset: asset, date: day.days.ago.to_date, open: close, high: close, low: close, close: close)
      end
    end
  end

  def buy(asset, shares, paid)
    position = create(:position, portfolio: portfolio, asset: asset, shares: shares, avg_cost: paid, opened_at: 5.months.ago)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: shares, price_per_share: paid,
                   currency: "USD", fx_rate_at_execution: 18.9, executed_at: 5.months.ago)
  end

  def screen(width, height, scale: 2)
    page.driver.browser.page.command("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: scale, mobile: false)
  end

  def save(name, **clip)
    shot = page.driver.browser.page.command("Page.captureScreenshot", format: "webp", quality: 90, **clip)
    File.binwrite(folder.join("#{name}.webp"), Base64.decode64(shot.fetch("data")))
  end

  # The site shows each picture in the mode the reader chose.
  def both_modes(name, **clip)
    { name => false, "#{name}-dark" => true }.each do |file, dark|
      page.execute_script("document.documentElement.classList.toggle('dark', arguments[0])", dark)
      sleep 0.3
      save(file, **clip)
    end
    page.execute_script("document.documentElement.classList.remove('dark')")
  end

  def settle
    expect(page).to have_css("main")
    page.execute_script("document.documentElement.style.scrollBehavior = 'auto'; document.querySelector('.progress-bar')?.remove(); document.activeElement?.blur()")
    sleep 0.4
  end

  # `from` scrolls until that element sits under the header.
  def take(name, path = nil, from: nil, above: 0)
    visit path if path
    yield if block_given?
    settle
    page.execute_script("scrollTo(0, arguments[0].getBoundingClientRect().top + scrollY - 92 - arguments[1])", find(from), above) if from
    both_modes(name)
  end

  # From the top of the first element to the bottom of the last one.
  def close_up(name, path, above: 0)
    visit path
    settle
    first, last = Array(yield).values_at(0, -1)
    left, top, width, height = page.evaluate_script("(() => { const a = arguments[0].getBoundingClientRect(), b = arguments[1].getBoundingClientRect(); return [a.left, a.top + scrollY, a.width, b.bottom - a.top] })()", first, last)
    both_modes(name, captureBeyondViewport: true, clip: { x: left - 16, y: top + 1 - above, width: width + 32, height: height + 8 + above, scale: 1.5 })
  end

  before do
    (user.alert_preference || user.build_alert_preference).update!(urgent_email: true)
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17.5)
    (0..250).each { |day| FxRateHistory.record(base: "USD", quote: "MXN", date: day.days.ago.to_date, rate: 17.5 + (day * 0.009), source: "banxico") }
    (0..40).each { |week| CetesRateHistory.record(term: "28", date: (week * 7).days.ago.to_date, rate: 6.9) }
    index = create(:market_index, symbol: "SPX", name: "S&P 500")
    (1..250).each { |day| create(:market_index_history, market_index: index, date: day.days.ago.to_date, close_value: day == 45 ? 6_900 : 6_400, interval: "1d") }
    spy = company("SPY", "S&P 500", price: 642, high: 660, asset_type: :etf)

    @chips = company("LUNA", "Luna Chips", price: 178, high: 205, low: 120)
    cafe = company("CAFE", "Café Sierra", price: 70, high: 73, sector: "Consumer Defensive")
    nube = company("NUBE", "Nube Norte", price: 312, high: 330)
    bitcoin = company("BTC", "Bitcoin", price: 84_000, high: 122_000, sector: nil, asset_type: :crypto)
    buy(cafe, 3, 64)
    buy(nube, 1, 290)
    buy(bitcoin, 0.0015, 96_000)
    buy(spy, 0.2, 610)

    create(:asset_fundamental, asset: @chips, metrics: { "eps" => "6.02", "quarterly_revenue_growth" => "0.183" })
    portfolio.decisions.create!(asset: nube, kind: :keep, reason: "Sus clientes no se van", price: 305, created_at: 5.weeks.ago)
    portfolio.exit_prices.create!(asset: nube, side: "below", price: 250)
    portfolio.update!(before_buying: { "debt" => "no", "savings" => "yes", "horizon" => "long" })
    create(:earnings_event, asset: nube, report_date: 6.days.from_now.to_date)

    annual = @chips.company_reports.create!(form: "10-K", accession: "1", url: "https://example.com/anual", filed_on: 9.months.ago)
    quarter = @chips.company_reports.create!(form: "10-Q", accession: "2", url: "https://example.com/trimestral", filed_on: 2.weeks.ago)
    quarter.risks.create!(title: "Su cliente más grande empieza a hacer sus propios chips", fresh: true,
                          summary: "Pocos clientes hacen casi todas sus compras.", quote: "A small number of customers account for most of our sales.")
    annual.risks.create!(title: "Falla la fábrica que hace sus chips", summary: "Depende de una sola fábrica.", quote: "We rely on a single manufacturer.")
    ReportCheck.create!(asset: @chips, checked_at: Time.current, read_accession: "2")

    visit login_path
    fill_in "Correo electrónico", with: user.email
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
    expect(page).to have_css("main")
  end

  def buy_the_chips
    buy(@chips, 2, 178)
    @chips.update!(current_price: 148, price_updated_at: Time.current)
    portfolio.decisions.create!(asset: @chips, kind: :keep, reason: "Cada vez se usan más chips", exit_note: "si pierde a su cliente más grande", price: 178, created_at: 3.weeks.ago)
    portfolio.exit_prices.create!(asset: @chips, side: "below", price: 130)
  end

  def reach_the_exit
    @chips.company_reports.flat_map(&:risks).each { |risk| risk.update!(fresh: false) }
    @chips.update!(current_price: 129, price_updated_at: Time.current)
    portfolio.exit_prices.find_by!(asset: @chips).cross!(129)
  end

  def save_in_pesos
    InflationReading.create!(month: 1.month.ago.to_date.beginning_of_month, annual_rate: 3.9)
    ended = 1.month.ago.to_date.end_of_month
    month = portfolio.savings_statements.create!(provider: "cetesdirecto", period_start: ended.beginning_of_month, period_end: ended, opening_total: 11_430,
                                                 closing_total: 12_500, cash: 0, deposited: 1_000, withdrawn: 0)
    month.lots.create!(issuer: "CETES", series: "1", matures_on: ended + 45, titles: 850, price: 9.88, value: 8_398, rate: 7.1)
    month.lots.create!(issuer: "BONDDIA", series: "2", titles: 1_500, price: 2.73466667, value: 4_102, rate: 6.8)
  end

  # Four phones side by side for the README, which cannot lay them out itself.
  def strip
    steps = { "piensas" => "Think the purchase through", "decisiones" => "Your exit stays written", "hoy" => "Nothing to do today", "llego" => "It reached your price" }
    phones = steps.map do |name, caption|
      %(<figure><img src="file://#{folder.join("#{name}.webp")}"><figcaption>#{caption}</figcaption></figure>)
    end
    html = <<~HTML
      <meta charset="utf-8"><style>@font-face{font-family:Archivo;font-weight:400 900;src:url(file://#{Rails.root.join("app/assets/fonts/archivo-latin.woff2")})}
      body{margin:0;padding:56px 48px 44px;box-sizing:border-box;width:1600px;display:grid;grid-template-columns:repeat(4,1fr);gap:40px;background:#{BrandAssets.color("fall-mild")};font:700 26px/1.2 Archivo}
      figure{margin:0}img{display:block;width:100%;box-sizing:border-box;border:9px solid #{BrandAssets.color("fg-default")};border-radius:40px}figcaption{padding:22px 6px 0;color:#{BrandAssets.color("fall-mild-fg")}}</style>#{phones.join}
    HTML
    file = Rails.root.join("tmp/strip.html").tap { |path| path.write(html) }
    page.driver.browser.go_to("file://#{file}")
    screen(1600, page.evaluate_script("Math.ceil(document.body.getBoundingClientRect().height)"), scale: 1)
    sleep 0.5
    save("story")
  end

  it "takes them" do
    screen(390, 844)
    visit new_purchase_path(symbols: [ "LUNA" ])
    fill_in "¿Por qué?", with: "Cada vez se usan más chips"
    fill_in "¿Cuánto, en USD?", with: "360"
    fill_in "exit_#{@chips.id}", with: "130"
    fill_in "exit_note", with: "Si pierde a su cliente más grande"
    click_button "Ver qué cambia"
    expect(page).to have_text("Si cae como en su peor racha")
    take "piensas"

    buy_the_chips
    take "decisiones", decisions_path
    take "hoy", dashboard_path
    take("riesgos", market_asset_path("LUNA"), from: "#riesgos") { find("summary", text: "Su cliente más grande").click }
    take "compras", holdings_path
    close_up("mismo-dinero", holdings_path, above: 16) { [ find("#otro_lado"), find("section[aria-labelledby=otro_lado] ul") ] }
    close_up("te-toca", decisions_path) { find("li", text: "Esto no lo puedo vigilar") }
    close_up("sin-dato", market_asset_path("CAFE")) { all("section[aria-labelledby=como_esta] dl > *").to_a.drop(1) }

    reach_the_exit
    take "aviso", dashboard_path
    take "llego", market_asset_path("LUNA"), from: "section.border-fg-default", above: 72

    save_in_pesos
    take "ahorro", savings_path
    strip
  end
end
