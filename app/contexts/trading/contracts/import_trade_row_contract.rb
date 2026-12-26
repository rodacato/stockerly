module Trading
  module Contracts
    # Shape only. Unlike ExecuteTradeContract this does NOT check that the asset
    # exists: an unknown symbol is a resolvable finding the importer reports as
    # its own category, not a malformed row.
    class ImportTradeRowContract < ApplicationContract
      params do
        required(:asset_symbol).filled(:string)
        required(:side).filled(:string, included_in?: %w[buy sell])
        required(:shares).filled(:decimal)
        required(:price_per_share).filled(:decimal)
        required(:executed_at).filled(:string)
        optional(:fee).maybe(:decimal)
        required(:currency).filled(:string, included_in?: Asset::SUPPORTED_CURRENCIES)
        optional(:external_id).maybe(:string)
        optional(:net_amount).maybe(:decimal)
        optional(:fx_rate_at_execution).maybe(:decimal)
        optional(:splits_applied).maybe(:string)
      end

      rule(:shares) { key.failure(:greater_than_zero) if value <= 0 }
      rule(:price_per_share) { key.failure(:greater_than_zero) if value <= 0 }

      rule(:fx_rate_at_execution) { key.failure(:greater_than_zero) if value && value <= 0 }

      rule(:splits_applied, :executed_at) do
        next if values[:splits_applied].blank?

        executed_on = Date.parse(values[:executed_at]) rescue nil
        key.failure(:format?) unless Trading::Domain::AppliedSplits.valid?(values[:splits_applied], after: executed_on)
      end

      rule(:executed_at) do
        case Trading::Domain::TradeDate.fault(value)
        when :invalid then key.failure(:invalid_date)
        when :future  then key.failure(:future_trade_date)
        end
      end

      # The broker states what it charged; the row states shares and price.
      # When both are present they must agree, because a silent disagreement is
      # how a six-decimal column quietly loses money on fractional shares.
      rule(:net_amount, :shares, :price_per_share) do
        next if values[:net_amount].nil?

        computed = values[:shares] * values[:price_per_share]
        drift = (computed - values[:net_amount].abs).abs
        key(:net_amount).failure("does not match shares x price (off by #{drift.round(4)})") if drift > 0.01
      end
    end
  end
end
