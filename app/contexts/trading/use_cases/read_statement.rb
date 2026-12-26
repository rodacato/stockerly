require "csv"

module Trading
  module UseCases
    # A provider's PDF becomes the common CSV the importer already knows, or a month of
    # savings. The name, the address and the account never leave the text (ADR-034).
    class ReadStatement < ApplicationUseCase
      COLUMNS = %i[asset_symbol side shares price_per_share fee currency executed_at external_id splits_applied].freeze
      LIMIT = 5.megabytes

      def call(portfolio:, pdf:)
        return Failure([ :too_long, nil ]) if pdf.bytesize > LIMIT

        text = yield text_of(pdf)
        format = Domain::StatementFormats.of(text)
        return Failure([ :unknown_statement, nil ]) unless format

        format.kind == :savings ? Success([ :savings, format.savings(text) ]) : read_trades(portfolio, format, text)
      rescue Domain::StatementFormats::Unreadable, Date::Error, Regexp::TimeoutError
        Failure([ :unreadable, nil ])
      end

      private

      def read_trades(portfolio, format, text)
        trades = format.trades(text)
        return Failure([ :no_trades, nil ]) if trades.empty?

        assets = Domain::KnownAssets.by_symbol(trades.map(&:symbol).uniq)
        ids = Domain::StatementIds.new(portfolio, trades, assets)
        holdings, closes_on = format.holdings(text), format.closes_on(text)
        check = Domain::StatementCheck.new(portfolio, holdings: holdings, on: closes_on, ids: ids) if holdings && closes_on
        Success([ :trades, csv(trades, assets, ids), check ])
      end

      def text_of(pdf) = PythonRunner.call("pdf_text.py", input: pdf).fmap { |read| read.fetch("pages").join("\n") }

      def csv(trades, assets, ids)
        CSV.generate do |file|
          file << COLUMNS
          trades.each { |trade| file << row(trade, ids.of(trade), splits_since(assets[trade.symbol], trade.on)) }
        end
      end

      # A statement is printed in the shares of its day; what is saved here is in today's.
      def row(trade, id, splits)
        ratio = splits.reduce(1.to_d) { |product, split| product * split.ratio_to / split.ratio_from }
        [ trade.symbol, trade.side, plain(trade.shares * ratio), plain(trade.price / ratio), plain(trade.fee), "USD", trade.on.iso8601, id, Domain::AppliedSplits.dump(splits) ]
      end

      def splits_since(asset, on) = asset ? SplitAdjustment.where(asset: asset, ex_date: on.next_day..).order(:ex_date).to_a : []

      def plain(number) = number.to_s("F")
    end
  end
end
