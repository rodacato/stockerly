require "csv"

module Trading
  module Queries
    # Everything the owner recorded or wrote, for them to keep. Columns are named one
    # by one, so a new column never leaves the instance without someone choosing it.
    class Backup
      TRADE = %w[side shares price_per_share fee currency executed_at external_id fx_rate_at_execution].freeze
      DECISION = %w[id replaces_id kind reason exit_note exit_side exit_price price part amount wait_until settled_at reviewed_at purchase_key created_at].freeze
      PLAN = %w[stocks_share crypto_share fixed_income_share monthly_contribution].freeze
      SPLIT = %w[ex_date ratio_from ratio_to].freeze
      SAVINGS = %w[provider period_start period_end opening_total closing_total cash deposited withdrawn purchases].freeze
      LOT = %w[issuer series matures_on titles price value rate].freeze

      def initialize(user)
        @user = user
        @portfolio = user.portfolio
      end

      # What Trading::Domain::CsvRows reads. Fixed income is left to the JSON: the importer refuses it.
      def trades_csv
        CSV.generate do |csv|
          csv << %w[asset_symbol side shares price_per_share fee currency executed_at external_id fx_rate_at_execution splits_applied]
          trades.reject { |trade| trade.asset.asset_type_fixed_income? }.each do |trade|
            csv << [ trade.asset.symbol, trade.side, plain(trade.shares), plain(trade.price_per_share), plain(trade.fee),
                     trade.currency, trade.executed_at.iso8601(6), Domain::TradeIdentity.of(trade), trade.fx_rate_at_execution&.then { |rate| plain(rate) },
                     Domain::AppliedSplits.dump(splits_since(trade)) ]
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
          saved_links: rows(@portfolio.saved_links.includes(:asset).order(:id), %w[url title quote created_at]),
          watchlist: rows(@user.watchlist_items.includes(:asset).order(:id), %w[entry_price created_at]),
          splits_applied: rows(splits.values.flatten, SPLIT),
          savings: @portfolio.savings_statements.includes(:lots).order(:period_end).map { |month| month.slice(*SAVINGS).merge(lots: month.lots.map { |lot| lot.slice(*LOT) }) },
          scheduled_purchases: @portfolio.scheduled_purchases.order(:id).map { |purchase| purchase.slice(*%w[issuer amount weekday month_day]) },
          plan: @portfolio.plan&.slice(*PLAN),
          before_buying: @portfolio.before_buying
        }
      end

      private

      def trades = @trades ||= @portfolio.trades.kept.includes(:asset).order(:executed_at, :id).to_a

      def splits_since(trade) = splits.fetch(trade.asset_id, []).select { |split| trade.executed_at < split.ex_date }

      def splits = @splits ||= SplitAdjustment.includes(:asset).where(asset_id: @portfolio.trades.select(:asset_id)).order(:ex_date).group_by(&:asset_id)

      def rows(records, columns)
        records.map { |record| { symbol: record.asset.symbol }.merge(record.slice(*columns)) }
      end

      def plain(number) = number.to_d.to_s("F")
    end
  end
end
