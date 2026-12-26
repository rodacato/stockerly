require "rails_helper"

RSpec.describe "Descubrir", type: :request do
  let!(:user) { create(:user, email: "discover@example.com", password: "password123") }

  before { login_as(user) }

  describe "GET /discover" do
    it "returns success" do
      get discover_path
      expect(response).to have_http_status(:ok)
    end

    it "renders the calendar, the block that needs no credential" do
      get discover_path

      expect(response.body).to include("Calendario")
      expect(response.body).to include("Banxico")
      expect(response.body).to include("Fed")
    end

    # Olas, reportes and titulares read Alpaca, which no instance has yet.
    # The screen names what is missing instead of drawing empty cards.
    it "says which credential the other blocks are waiting on" do
      get discover_path

      expect(response.body).to include("Conecta Alpaca")
      expect(response.body).to include(admin_integrations_path)
    end

    # A connected credential whose job has not run yet still has nothing to
    # show, so what retires the notice is world data, not the integration row.
    it "keeps the notice while there is no world data, connected or not" do
      create(:integration, provider_name: "Alpaca", connection_status: :connected)

      get discover_path

      expect(response.body).to include("Conecta Alpaca")
    end

    # The state covers two causes and the copy named one, so a working install
    # waiting on its first sweep was told it was misconfigured.
    it "names the second cause as well as the missing credential" do
      create(:integration, provider_name: "Alpaca", connection_status: :connected)

      get discover_path

      expect(response.body).to include(I18n.t("discover.show.conecta_pendiente"))
    end
  end

  # A headline's age reads the way the asset detail's news does, and the link
  # leaves without telling the source where it came from.
  describe "titulares" do
    around do |example|
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      example.run
    ensure
      Rails.cache = original
    end

    it "dates a headline with the app's relative age and opens it without a referrer" do
      Rails.cache.write(WarmDiscoverJob::HEADLINES_KEY, { headlines: [
        { title: "TSMC eleva su guía", source: "Reuters", related_ticker: "SMH",
          published_at: 3.hours.ago, url: "https://example.com/tsmc" }
      ], generated_at: Time.current })

      get discover_path

      expect(response.body).to include("SMH · Reuters · hace 3 h")
      expect(Capybara.string(response.body).find_link("TSMC eleva su guía")[:rel]).to eq("noopener noreferrer")
    end
  end

  # The mobile bar carries no title, so the shell emits an sr-only h1 for the
  # screens whose artboard has none. This one's does, so it renders its own —
  # and the shell must stand down, because two h1s on a page is a defect.
  describe "its heading" do
    # Two h1s sit in the DOM on every screen — the desktop bar's and the
    # mobile one — and CSS picks. What must not happen is a third.
    it "adds no h1 beyond what a screen without its own heading has" do
      get dashboard_path
      baseline = response.body.scan("<h1").size

      get discover_path

      expect(response.body.scan("<h1").size).to eq(baseline)
    end

    it "is the screen's own, visible below lg rather than the shell's sr-only" do
      get discover_path

      expect(response.body).to match(/<h1[^>]*lg:sr-only[^>]*>\s*Descubrir/)
      expect(response.body).not_to include('<h1 class="sr-only lg:hidden">')
    end
  end

  describe "the nav" do
    it "is off the menu and still answers at its URL" do
      get dashboard_path
      expect(response.body).not_to include(%(href="#{discover_path}"))

      get discover_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "authentication guard" do
    it "redirects to login when not authenticated" do
      delete logout_path
      get discover_path
      expect(response).to redirect_to(login_path)
    end
  end

  describe "Olas" do
    # :null_store is the test default and this screen's only storage is the
    # cache, so without a real one these would assert against nothing.
    let(:memory) { ActiveSupport::Cache::MemoryStore.new }
    let(:wave) do
      MarketData::Discover::WaveRanking::Wave.new(
        symbol: "SMH", name: "Semiconductores", group: "sectores",
        change_percent: 8.4, vs_baseline: 5.2, closes: [ 100.0, 104.0, 108.0 ],
        referents: [ "NVDA" ]
      )
    end

    before do
      allow(Rails).to receive(:cache).and_return(memory)
      cache_waves(wave)
    end

    def wave_for(symbol, group: "sectores", name: symbol)
      MarketData::Discover::WaveRanking::Wave.new(
        symbol: symbol, name: name, group: group, change_percent: 1.0,
        vs_baseline: nil, closes: [ 100.0, 101.0 ], referents: []
      )
    end

    def cache_waves(*waves)
      memory.write(WarmDiscoverJob::CACHE_KEY,
                   { waves: waves.flatten, since: 8.days.ago.to_date, generated_at: Time.current })
    end

    it "ranks the basket with its move and its distance from the baseline" do
      get discover_path

      expect(response.body).to include("SMH", "Semiconductores", "8.4%", "5.2")
    end

    # D94: D73 dropped the artboard's arrow for want of anyone asking to browse
    # the rest. Somebody asked, so the seventeen open in place.
    it "names what each basket is, not only which one it is" do
      get discover_path

      expect(response.body).to include("Semiconductores · sector")
    end

    it "opens the rest in place rather than on a fourth screen" do
      cache_waves(wave, %w[AAA BBB CCC DDD].map { |s| wave_for(s) },
                  wave_for("EWW", group: "geografia", name: "México"))

      get discover_path

      expect(response.body).to include("Ver las 6 canastas con datos en la ventana")
      expect(response.body).to include("México")
      expect(response.body).to include("geografía")
      expect(response.body).not_to match(/href="[^"]*canastas/)
    end

    # The disclosure re-grouped every wave, so the five cards above appeared a
    # second time 300px lower, in a treatment that ordered them differently.
    it "opens only the baskets the cards above have not already shown" do
      cache_waves(wave, %w[AAA BBB CCC DDD EEE].map { |s| wave_for(s) })

      get discover_path

      expect(Capybara.string(response.body).all("li", text: "SMH").size).to eq(1)
      expect(response.body).to include("EEE")
    end

    # Negative: with five or fewer there is no rest, and a disclosure that opens
    # on nothing is a dead affordance.
    it "offers no disclosure when the cards already carry every basket" do
      get discover_path

      expect(response.body).not_to include("<details")
    end

    # The one native <details> on a screen with a full design system shipped the
    # operating system's triangle.
    it "draws its own affordance instead of the browser's triangle" do
      cache_waves(wave, %w[AAA BBB CCC DDD EEE].map { |s| wave_for(s) })

      get discover_path
      summary = response.body[/<summary[^>]*>/]

      expect(summary).to include("list-none")
      expect(summary).to include("[&::-webkit-details-marker]:hidden")
    end

    describe "the baseline note" do
      it "says the ruler is SPY on a basket flagged in the catalogue" do
        cache_waves(wave_for("EWW", group: "geografia", name: "México"))

        get discover_path

        expect(response.body).to include("La referencia es SPY; no se usa una serie de referencia mexicana.")
      end

      it "stays off a basket the catalogue does not flag" do
        get discover_path

        expect(response.body).not_to include("serie de referencia mexicana")
      end
    end

    describe "the age of the waves" do
      def cache_aged(age)
        memory.write(WarmDiscoverJob::CACHE_KEY,
                     { waves: [ wave ], since: Date.current - 8, generated_at: age && (Time.current - age) })
      end

      it "stays silent at 5 h 59 min" do
        cache_aged(5.hours + 59.minutes)

        get discover_path

        expect(response.body).not_to include("datos de hace")
      end

      it "states the age in hours at 6 h 1 min" do
        cache_aged(6.hours + 1.minute)

        get discover_path

        expect(response.body).to include("datos de hace 6 horas")
      end

      it "stays silent when the cache carries no timestamp" do
        cache_aged(nil)

        get discover_path

        expect(response.body).not_to include("datos de hace")
      end
    end

    describe "the window" do
      def cache_window(days)
        memory.write(WarmDiscoverJob::CACHE_KEY,
                     { waves: [ wave ], since: Date.current - days, generated_at: Time.current })
      end

      it "states the 7-day floor beside the date" do
        cache_window(7)

        get discover_path

        expect(response.body).to include("· 7 días")
      end

      it "states the 90-day ceiling of a first visit" do
        cache_window(90)

        get discover_path

        expect(response.body).to include("· 90 días")
      end

      it "counts from when the ranking was computed, so a cached read does not stretch it" do
        memory.write(WarmDiscoverJob::CACHE_KEY,
                     { waves: [ wave ], since: Date.current - 9, generated_at: 2.days.ago })

        get discover_path

        expect(response.body).to include("· 7 días")
      end

      it "prints only the date when the cache carries no timestamp to measure from" do
        memory.write(WarmDiscoverJob::CACHE_KEY, { waves: [ wave ], since: 8.days.ago.to_date })

        get discover_path

        expect(response.body).to include("desde tu última visita")
        expect(response.body).not_to match(/· \d+ días?/)
      end
    end

    describe "navigation" do
      it "links a catalogue symbol in a card to its asset page" do
        create(:asset, symbol: "NVDA")
        cache_waves(wave_for("NVDA"))

        get discover_path
        expect(Capybara.string(response.body)).to have_link(href: market_asset_path("NVDA", from: "discover"))

        get market_asset_path("NVDA")
        expect(response).to have_http_status(:ok)
      end

      it "links a basket-only symbol, and the target answers with the unknown-asset page" do
        create(:integration, provider_name: "Yahoo Finance")
        stub_yfinance_search("URA", results: [])
        cache_waves(wave)

        get discover_path
        expect(Capybara.string(response.body)).to have_link(href: market_asset_path("SMH", from: "discover"))

        get market_asset_path("URA")
        expect(response).to have_http_status(:not_found)
        expect(response.body).to include("No encontré ese activo.")
      end

      it "links the rows inside the disclosure too" do
        cache_waves(wave, %w[AAA BBB CCC DDD].map { |s| wave_for(s) }, wave_for("EWW", group: "geografia"))

        get discover_path
        details = Capybara.string(response.body).find("details")

        expect(details).to have_link(href: market_asset_path("EWW", from: "discover"), visible: :all)
      end

      it "links nothing when there are no waves" do
        memory.delete(WarmDiscoverJob::CACHE_KEY)

        get discover_path

        expect(response.body).not_to include("/market/")
      end
    end

    it "says there is no exposure when none of the referents is held" do
      get discover_path

      expect(response.body).to include("sin exposición")
    end

    it "names the holding that already gives exposure" do
      portfolio = user.portfolio || create(:portfolio, user: user)
      nvda = create(:asset, symbol: "NVDA")
      create(:position, portfolio: portfolio, asset: nvda, status: :open)

      get discover_path

      expect(response.body).to include("ya vía NVDA")
      expect(response.body).not_to include("sin exposición")
    end

    # D145: WaveRanking derives change_percent from the same closes the
    # sparkline draws, and the stroke sign is that same subtraction.
    it "states the move once instead of redrawing it as a shape" do
      get discover_path

      expect(response.body).to include("8.4%")
      expect(response.body).not_to include("<polyline")
      expect(response.body).not_to include("h-8 w-16")
    end

    # D144: the only datum on the screen that knows who the reader is was the
    # smallest type on it, third in the stack under the basket's own name.
    describe "the exposure chip" do
      def chip_class(body, text)
        Capybara.string(body).find("span", text: text, match: :first)[:class]
      end

      def hold_a_referent
        portfolio = user.portfolio || create(:portfolio, user: user)
        create(:position, portfolio: portfolio, asset: create(:asset, symbol: "NVDA"), status: :open)
      end

      it "reads at the row's second rank rather than its smallest type" do
        get discover_path

        expect(chip_class(response.body, "sin exposición")).to include("text-xs")
        expect(chip_class(response.body, "sin exposición")).not_to include("text-[10px]")
      end

      it "sits on the symbol's line, above the name and the group" do
        get discover_path

        expect(response.body.index("sin exposición")).to be < response.body.index("Semiconductores ·")
      end

      # Colour encodes a verdict, so the chip may take none in either state:
      # a coloured "sin exposición" would read as act here (ADR-0001, D31).
      it "takes no semantic colour whether or not a referent is held" do
        get discover_path
        empty = chip_class(response.body, "sin exposición")

        hold_a_referent
        get discover_path
        held = chip_class(response.body, "ya vía NVDA")

        expect(empty).to eq(held)
        expect(empty).to include("text-fg-subtle", "bg-bg-muted")
        expect(empty).not_to match(/positive|negative/)
      end
    end

    it "retires the Alpaca notice once there are waves to show" do
      get discover_path

      expect(response.body).not_to include("Conecta Alpaca")
    end

    it "shows no Olas block at all when the job has not run" do
      memory.delete(WarmDiscoverJob::CACHE_KEY)

      get discover_path

      expect(response.body).not_to include("Olas")
    end
  end

  describe "Titulares" do
    let(:memory) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(Rails).to receive(:cache).and_return(memory)
      memory.write(WarmDiscoverJob::HEADLINES_KEY, { headlines: [
        { title: "TSMC eleva su guía anual", source: "Reuters", url: "https://example.com/1",
          published_at: 3.hours.ago, related_ticker: "SMH" }
      ], generated_at: Time.current })
    end

    it "shows the headline with the basket it belongs to and its source" do
      get discover_path

      expect(response.body).to include("TSMC eleva su guía anual", "SMH", "Reuters")
    end

    it "links out to the article" do
      get discover_path

      expect(response.body).to include("https://example.com/1")
    end

    it "counts as world data, so the Alpaca notice steps aside" do
      get discover_path

      expect(response.body).not_to include("Conecta Alpaca")
    end

    it "shows no block when the job has not run" do
      memory.delete(WarmDiscoverJob::HEADLINES_KEY)

      get discover_path

      expect(response.body).not_to include("Titulares")
    end
  end

  # D31's disposability contract, pinned: this screen owns no table, so
  # deleting it must never require a migration.
  it "reads no ActiveRecord model of its own" do
    expect(defined?(DiscoverItem)).to be_nil
    expect(ActiveRecord::Base.connection.tables).not_to include("discover_items")
  end
end
