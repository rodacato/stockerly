module MarketData
  module Gateways
    # Driven adapter: Yahoo Finance through the yfinance Python library.
    #
    # The only way in: a plain Ruby client is blocked on its TLS fingerprint,
    # and the endpoints that survive that still answer 401 without a session
    # crumb. yfinance handles both, which is why this is now the whole of
    # Yahoo Finance here — prices, history, index levels, BMV dividends,
    # BMV splits and BMV earnings.
    #
    # It is deliberately rate limited well below anything Yahoo would notice.
    class YfinanceGateway < MarketDataGateway
      include Dry::Monads[:result]
      include MarketData::Domain::SafeDecimal

      PROVIDER = "Yahoo Finance"
      SCRIPT = "yahoo.py".freeze
      # Far enough back to catch the quarter that just reported -- and its
      # actual EPS -- without pouring six years of history into the table.
      HISTORY_WINDOW_DAYS = 180
      PERIODS = { 7 => "5d", 30 => "1mo", 90 => "3mo", 365 => "1y", 730 => "2y" }.freeze
      SPLIT_TOLERANCE = Rational(1, 1000)
      # Yahoo's own tickers on the left, the symbols MarketIndex stores on the right.
      INDEX_SYMBOL_MAP = {
        "^GSPC" => "SPX",
        "^IXIC" => "NDX",
        "^DJI"  => "DJI",
        "^FTSE" => "UKX",
        "^MXX"  => "IPC",
        "^VIX"  => "VIX"
      }.freeze
      # The same knowledge the other way round. An index reaches this gateway
      # as an Asset under the symbol the catalogue stores -- VIX, not ^VIX --
      # and Yahoo answers to its own ticker only, so the caret is put back here
      # rather than kept as one provider_symbols row per index in production.
      YAHOO_SYMBOLS = INDEX_SYMBOL_MAP.invert.freeze
      OVERVIEW_TEXT = {
        name: "longName", description: "longBusinessSummary", sector: "sector",
        industry: "industry", currency: "currency", country: "country"
      }.freeze
      OVERVIEW_NUMBERS = {
        market_cap: "marketCap", pe_ratio: "trailingPE", forward_pe: "forwardPE",
        peg_ratio: "pegRatio", book_value: "bookValue", eps: "trailingEps",
        dividend_per_share: "dividendRate", profit_margin: "profitMargins",
        operating_margin: "operatingMargins", return_on_equity: "returnOnEquity",
        return_on_assets: "returnOnAssets", revenue_ttm: "totalRevenue",
        gross_profit_ttm: "grossProfits", ebitda: "ebitda", revenue_per_share: "revenuePerShare",
        beta: "beta", shares_outstanding: "sharesOutstanding", ev_to_revenue: "enterpriseToRevenue",
        ev_to_ebitda: "enterpriseToEbitda", price_to_sales: "priceToSalesTrailing12Months",
        price_to_book: "priceToBook", fifty_two_week_high: "fiftyTwoWeekHigh",
        fifty_two_week_low: "fiftyTwoWeekLow", analyst_target_price: "targetMeanPrice",
        quarterly_earnings_growth: "earningsQuarterlyGrowth", quarterly_revenue_growth: "revenueGrowth"
      }.freeze

      def self.source_id
        "#{PROVIDER}/yfinance"
      end

      def fetch_price(symbol)
        run("quote", symbol).fmap do |data|
          {
            symbol: symbol,
            price: data["price"].to_d,
            change_percent: data["change_percent"].to_d,
            volume: data["volume"]&.to_i,
            as_of: parse_time(data["as_of"])
          }
        end
      end

      # Returns Success([{ date:, open:, high:, low:, close:, volume: }, ...])
      # The bridge asks for a period, so the range becomes a day count here.
      def fetch_historical(symbol, from_date = 30.days.ago.to_date, to_date = Date.current)
        days = (to_date.to_date - from_date.to_date).to_i

        run("history", symbol, period_for(days)).fmap do |bars|
          bars.map do |bar|
            {
              date: Date.parse(bar["date"]),
              open: bar["open"].to_d,
              high: bar["high"].to_d,
              low: bar["low"].to_d,
              close: bar["close"].to_d,
              volume: bar["volume"]&.to_i
            }
          end
        end
      end

      # Returns Success([{ ex_date:, pay_date:, amount_per_share:, currency: }, ...])
      # Shape matches AlpacaGateway#fetch_dividends, so the two are interchangeable.
      # Yahoo reports no currency, so the caller falls back to the asset's.
      def fetch_dividends(symbol)
        run("dividends", symbol).fmap do |entries|
          entries.map do |entry|
            { ex_date: Date.parse(entry["date"]), pay_date: nil,
              amount_per_share: entry["amount"].to_d, currency: nil, split_adjusted: true }
          end
        end
      end

      # Yahoo reports a split as a single ratio, so a 4:1 arrives as 4.0, a
      # 1-for-20 reverse split as 0.05 and a 3-for-2 as 1.5; the fraction is
      # recovered to the third decimal. A reverse split is recovered through its
      # reciprocal, so a 1-for-100 is not swallowed by the tolerance.
      # Returns Success([{ date:, numerator:, denominator: }, ...])
      def fetch_splits(symbol)
        splits = run("splits", symbol)
        # What never split has no data, which is an answer.
        return Success([]) if splits.failure? && splits.failure.first == :not_found

        splits.fmap do |entries|
          entries.filter_map do |entry|
            ratio = entry["ratio"].to_d
            next if ratio.zero?

            fraction = ratio >= 1 ? ratio.to_r.rationalize(SPLIT_TOLERANCE) : 1 / (1 / ratio.to_r).rationalize(SPLIT_TOLERANCE)
            { date: Date.parse(entry["date"]), numerator: fraction.numerator, denominator: fraction.denominator }
          end
        end
      end

      # Yahoo's quoteSummary endpoint answers 401 without a session crumb, which
      # is what left BMV earnings unsynced; yfinance carries the crumb itself.
      # Returns Success([{ report_date:, timing:, estimated_eps:, actual_eps: }, ...])
      def fetch_earnings(symbol)
        floor = Date.current - HISTORY_WINDOW_DAYS
        run("earnings", symbol).fmap do |entries|
          entries.filter_map do |entry|
            date = Date.parse(entry["date"])
            next if date < floor

            { report_date: date, timing: timing_for(entry["hour"]),
              estimated_eps: entry["estimated_eps"]&.to_d, actual_eps: entry["actual_eps"]&.to_d }
          end
        end
      end

      # The three financial statements, in the shape `SyncStatementsJob` already
      # persists — `{ symbol:, annual_reports:, quarterly_reports: }` with
      # snake_case keys. Yahoo answers all three for free and returns five
      # annual periods; Alpha Vantage's free tier serves two of the three and
      # refuses BALANCE_SHEET outright as premium, which is what left the whole
      # `health` category — and two of the three chip-bearing metrics — empty on
      # every asset. See D109.
      #
      # Returns Success({ symbol:, annual_reports: [...], quarterly_reports: [...] })
      def fetch_balance_sheet(symbol)
        fetch_statement(symbol, "balance_sheet")
      end

      def fetch_income_statement(symbol)
        fetch_statement(symbol, "income_statement")
      end

      def fetch_cash_flow(symbol)
        fetch_statement(symbol, "cash_flow") { |report| with_common_dividends(report) }
      end

      # Company profile and trailing ratios, keyed the way `AssetFundamental`'s
      # OVERVIEW row has always stored them.
      #
      # Returns Success({ symbol:, name:, eps:, market_cap:, ... })
      def fetch_overview(symbol)
        run("overview", symbol).fmap do |info|
          numbers = OVERVIEW_NUMBERS.transform_values { |key| safe_decimal(info[key]) }
          # `dividendYield` is the one ratio in `info` that arrives as a percent.
          yield_fraction = safe_decimal(info["dividendYield"])&./(100)

          { symbol: symbol, **OVERVIEW_TEXT.transform_values { |key| info[key] }, **numbers,
            dividend_yield: yield_fraction }
        end
      end

      # Index levels have no sanctioned source: Alpaca has none, Massive charges
      # for them, and DataBursatil's feed has been frozen since 2026-06-26.
      # Returns Success([{ symbol:, value:, change_percent:, is_open: }, ...])
      def fetch_index_quotes(symbols = INDEX_SYMBOL_MAP.keys)
        quotes = symbols.filter_map do |yahoo_symbol|
          result = fetch_price(yahoo_symbol)
          next unless result.success?

          quote = result.value!
          {
            symbol: INDEX_SYMBOL_MAP.fetch(yahoo_symbol, yahoo_symbol),
            value: quote[:price],
            change_percent: quote[:change_percent],
            is_open: yahoo_symbol == "^MXX" ? MarketHours.bmv_market_open? : MarketHours.us_market_open?
          }
        end

        return Failure([ :not_found, "No index quotes from #{PROVIDER}" ]) if quotes.empty?

        Success(quotes)
      end

      # Matching nothing is Success([]), not a failure: "no such ticker" and
      # "the provider is down" have to stay distinguishable upstream.
      def search_tickers(query)
        run("search", query).fmap do |matches|
          matches.map do |match|
            {
              symbol: match["symbol"],
              name: match["name"],
              quote_type: match["quote_type"],
              exchange: match["exchange"],
              sector: match["sector"]
            }
          end
        end
      end

      private

      # A statement with no periods at all is a failure the script already
      # names, so an empty Success can never reach the job and write nothing.
      def fetch_statement(symbol, kind, &normalize)
        normalize ||= :itself.to_proc
        run(kind, symbol).fmap do |payload|
          { symbol: symbol,
            annual_reports: (payload["annual_reports"] || []).map(&normalize),
            quarterly_reports: (payload["quarterly_reports"] || []).map(&normalize) }
        end
      end

      # Some issuers file common dividends only inside Cash Dividends Paid, which
      # also carries preferred: ASML's is all common, MSTR's all preferred.
      def with_common_dividends(report)
        cash = report["cash_dividends_paid"]
        return report if report["dividend_payout"] || !cash

        common = cash.to_d - report["preferred_stock_dividend_paid"].to_d
        common.zero? ? report : report.merge("dividend_payout" => common.to_s("F"))
      end

      def run(command, symbol, *extra)
        check = RateLimiter.check!(PROVIDER)
        return check if check.failure?

        PythonRunner.call(SCRIPT, command, YAHOO_SYMBOLS.fetch(symbol, symbol), *extra)
      end

      # The hour Yahoo publishes is the only signal separating a pre-open report
      # from a post-close one, and it arrives in the exchange's own timezone.
      def timing_for(hour)
        hour.to_i < 12 ? :before_market_open : :after_market_close
      end

      def period_for(days)
        PERIODS.find { |limit, _| days <= limit }&.last || "max"
      end

      def parse_time(value)
        value.present? ? Time.zone.parse(value) : nil
      rescue ArgumentError
        nil
      end
    end
  end
end
