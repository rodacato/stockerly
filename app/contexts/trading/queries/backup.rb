require "csv"

module Trading
  module Queries
    # Everything the owner recorded or wrote, for them to keep. Columns are named one
    # by one, so a new column never leaves the instance without someone choosing it.
    class Backup
      TRADE = %w[side shares price_per_share fee currency executed_at external_id fx_rate_at_execution].freeze
      DECISION = %w[id replaces_id kind reason exit_note exit_side exit_price price part amount wait_until settled_at purchase_key created_at].freeze
      PLAN = %w[stocks_share crypto_share fixed_income_share monthly_contribution].freeze
      SPLIT = %w[ex_date ratio_from ratio_to].freeze

      def initialize(user)
        @user = user
        @portfolio = user.portfolio
      end

      # What Trading::Domain::CsvRows reads. Fixed income is left to the JSON: the importer refuses it.
      def trades_csv
        CSV.generate do |csv|
          csv << (Domain::CsvRows::KEYS - [ :net_amount ])
          trades.reject { |trade| trade.asset.asset_type_fixed_income? }.each do |trade|
            csv << [ trade.asset.symbol, trade.side, plain(trade.shares), plain(trade.price_per_share), plain(trade.fee),
                     trade.currency, trade.executed_at.iso8601(6), trade.external_id ]
          end
        end
      end

      def to_h
        {
          made_at: Time.current.iso8601,
          trades: rows(trades, TRADE),
          positions: rows(@portfolio.positions.includes(:asset).order(:id), %w[shares avg_cost status opened_at closed_at maturity_date]),
          exit_prices: rows(@portfolio.exit_prices.includes(:asset).order(:id), ExitPrice::MEMORY),
          decisions: rows(@portfolio.decisions.includes(:asset).order(:id), DECISION),
          watchlist: rows(@user.watchlist_items.includes(:asset).order(:id), %w[entry_price created_at]),
          splits_applied: rows(SplitAdjustment.includes(:asset).where(asset_id: @portfolio.trades.select(:asset_id)).order(:ex_date), SPLIT),
          plan: @portfolio.plan&.slice(*PLAN),
          before_buying: @portfolio.before_buying
        }
      end

      private

      def trades = @trades ||= @portfolio.trades.kept.includes(:asset).order(:executed_at, :id).to_a

      def rows(records, columns)
        records.map { |record| { symbol: record.asset.symbol }.merge(record.slice(*columns)) }
      end

      def plain(number) = number.to_d.to_s("F")
    end
  end
end
