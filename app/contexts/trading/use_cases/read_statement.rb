require "csv"

module Trading
  module UseCases
    # A provider's PDF becomes the common CSV the importer already knows. Only the
    # trades leave this class: the name, the address and the account stay in the PDF.
    class ReadStatement < ApplicationUseCase
      COLUMNS = %i[asset_symbol side shares price_per_share fee currency executed_at external_id splits_applied].freeze
      LIMIT = 5.megabytes

      def call(portfolio:, pdf:)
        return Failure([ :too_long, nil ]) if pdf.bytesize > LIMIT

        text = yield text_of(pdf)
        return Failure([ :unknown_statement, nil ]) unless Domain::BitsoStatement.matches?(text)

        trades = Domain::BitsoStatement.trades(text)
        trades.empty? ? Failure([ :no_trades, nil ]) : Success(csv(portfolio, trades))
      rescue Domain::BitsoStatement::Unreadable
        Failure([ :unreadable, nil ])
      end

      private

      def text_of(pdf) = PythonRunner.call("pdf_text.py", input: pdf).fmap { |read| read.fetch("pages").join("\n") }

      def csv(portfolio, trades)
        assets = Asset.where(symbol: trades.map(&:symbol)).index_by(&:symbol)
        ids = Domain::StatementIds.new(portfolio, trades, assets)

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
