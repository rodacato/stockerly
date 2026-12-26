module MarketData
  module Gateways
    # Driven adapter: the reports US companies file with the SEC. Free and without a key, but it
    # asks every client to say who runs it: the contact is the owner's to give, never taken from
    # the account.
    # Docs: https://www.sec.gov/os/accessing-edgar-data
    class SecEdgarGateway
      include Dry::Monads[:result]

      PROVIDER = "SEC".freeze
      CONTACT_KEY = "sec_contact_email".freeze
      TICKERS_URL = "https://www.sec.gov/files/company_tickers.json".freeze
      SUBMISSIONS_URL = "https://data.sec.gov/submissions/CIK%s.json".freeze
      DOCUMENT_URL = "https://www.sec.gov/Archives/edgar/data/%s/%s/%s".freeze
      TIMEOUT = 30
      LARGEST = 25.megabytes
      # They allow ten requests a second.
      PAUSE = 0.2
      # Quarterly reports read from a company that has no annual one yet.
      NEWLY_LISTED = 3

      def self.contact = SiteConfig.get(CONTACT_KEY).presence

      def initialize(contact: self.class.contact, pause: PAUSE)
        @contact = contact
        @pause = pause
      end

      # Success(cik) or Failure(:not_listed): a company outside the US files elsewhere.
      def cik_of(symbol)
        tickers.bind do |rows|
          row = rows.values.find { |company| company["ticker"].to_s.casecmp?(symbol.tr(".", "-")) }
          row ? Success(row["cik_str"].to_s) : Failure([ :not_listed, symbol ])
        end
      end

      # The last annual report and the quarterly ones after it, newest first. A company listed here
      # and based elsewhere files other forms, which is Failure(:not_listed) too.
      def reports_of(cik)
        get_json(format(SUBMISSIONS_URL, cik.rjust(10, "0"))).bind do |body|
          recent = body.dig("filings", "recent").to_h
          rows = recent.values_at("form", "accessionNumber", "filingDate", "primaryDocument").then { |columns| columns.all? ? columns.transpose : [] }
          filed = rows.filter_map { |form, accession, on, document| report(cik, form, accession, on, document) if form.in?([ CompanyReport::ANNUAL, CompanyReport::QUARTERLY ]) }
          annual = filed.index { |report| report[:form] == CompanyReport::ANNUAL }
          filed.empty? ? Failure([ :not_listed, cik ]) : Success(filed.first(annual ? annual + 1 : NEWLY_LISTED))
        end
      end

      def document(url) = get(url)

      private

      def report(cik, form, accession, on, document)
        { form: form, accession: accession, filed_on: Date.iso8601(on), url: format(DOCUMENT_URL, cik, accession.delete("-"), ERB::Util.url_encode(document)) }
      end

      def tickers = @tickers ||= get_json(TICKERS_URL)

      def get_json(url)
        get(url).bind { |body| Success(JSON.parse(body)) }
      rescue JSON::ParserError
        Failure([ :gateway_error, "#{PROVIDER}: malformed response" ])
      end

      def get(url)
        return Failure([ :no_contact, PROVIDER ]) unless @contact

        sleep(@pause)
        response = connection.get(url)
        return Failure([ :gateway_error, "#{PROVIDER}: #{response.status}" ]) unless response.success?
        return Failure([ :gateway_error, "#{PROVIDER}: too large" ]) if response.body.bytesize > LARGEST

        Success(response.body)
      rescue Faraday::Error => e
        Failure([ :gateway_error, e.message.gsub(@contact, "[contact]") ])
      end

      def connection
        @connection ||= Faraday.new(headers: { "User-Agent" => "Stockerly #{@contact}" }) do |f|
          f.options.timeout = TIMEOUT
          f.options.open_timeout = TIMEOUT
        end
      end
    end
  end
end
