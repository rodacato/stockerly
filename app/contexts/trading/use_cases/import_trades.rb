module Trading
  module UseCases
    # Replays a batch of already-executed trades into the portfolio.
    #
    # Deliberately NOT fifty calls to ExecuteTrade. An import has different
    # invariants: it is ordered, it is idempotent, and its side effects belong
    # to the batch rather than to each row. Running it row-by-row through
    # ExecuteTrade fires three handlers per trade and makes the backdated
    # snapshot handler rebuild the same range once per trade.
    #
    # Every failure is batch-level and reports every offending row at once —
    # stopping on the first bad row of fifty tells you almost nothing.
    class ImportTrades < ApplicationUseCase
      # The four values every step below needs. They were threaded as four
      # parameters through five methods; naming the tuple is what that was
      # asking for.
      Batch = Data.define(:portfolio, :rows, :assets, :rates, :splits)

      def call(user:, rows:, dry_run: true, skip_unknown: false)
        portfolio = user.portfolio
        return Failure([ :not_found, "Portfolio not found" ]) unless portfolio

        parsed = yield validate_rows(rows)
        yield reject_repeated_ids(parsed)
        parsed, dropped = drop_unknown(parsed) if skip_unknown
        assets = yield resolve_assets(parsed)
        rates  = yield resolve_fx_rates(parsed)

        splits = yield splits_to_record(portfolio, parsed, assets)
        fresh, skipped = partition_already_imported(portfolio, parsed)
        yield refuse_oversold(portfolio, fresh, assets)
        report = build_report(fresh, skipped, dry_run, rates, user.preferred_currency)
                 .merge(dropped: dropped || {}, lines: Trading::Domain::ImportLines.call(portfolio: portfolio, rows: fresh, assets: assets, file_ids: parsed.pluck(:external_id).to_set))
        report[:kept_promises] = Trading::Domain::KeptPromises.new(portfolio, report[:lines])
        return Success(report) if dry_run

        batch = Batch.new(portfolio: portfolio, rows: fresh, assets: assets, rates: rates, splits: splits)
        commit(batch, report[:kept_promises])
        after_commit(batch, user)

        Success(report)
      end

      private

      # Whole symbols leave, never single rows. Dropping some rows of a symbol
      # would leave that position wrong by a number; dropping all of them
      # leaves it absent, which the report can state and the owner can fix.
      #
      # The batch stays all-or-nothing by default: this runs only when the
      # screen asked for it, so what the refusal protected against -- a
      # portfolio quietly missing trades -- still cannot happen by accident.
      def drop_unknown(parsed)
        resolvable = resolve_symbols(symbols_in(parsed)).keys.to_set
        kept, gone = parsed.partition { |row| resolvable.include?(row[:asset_symbol].upcase) }

        [ kept, gone.group_by { |row| row[:asset_symbol].upcase }.transform_values(&:size) ]
      end

      def validate_rows(rows)
        contract = Trading::Contracts::ImportTradeRowContract.new
        results = rows.each_with_index.map { |row, index| [ index + 1, contract.call(row) ] }
        invalid = results.reject { |_, result| result.success? }

        return Failure([ :invalid_rows, invalid.map { |number, result| { row: number, errors: result.errors.to_h } } ]) if invalid.any?

        Success(results.map { |_, result| result.to_h }.sort_by { |row| row[:executed_at] })
      end

      # Two rows claiming the same external_id are the same trade told twice, and
      # the unique index would refuse the second one mid-transaction -- a 500 on
      # the confirm step, after the preview said the batch was fine, because a
      # dry run never reaches the insert. Caught here it is a batch-level
      # refusal like every other, and it names the ids so the file can be fixed.
      def reject_repeated_ids(parsed)
        collisions = parsed.select { |row| row[:external_id].present? }
                           .group_by { |row| row[:external_id] }
                           .select { |_, rows| rows.size > 1 }
        return Success(parsed) if collisions.empty?

        Failure([ :repeated_external_ids, collisions.map { |id, rows| describe_collision(id, rows) }.sort ])
      end

      # The id alone is unactionable -- it was minted by whatever produced the
      # file, not written by the person reading the error. Naming the symbol and
      # the date turns it into two rows they can find.
      def describe_collision(id, rows)
        "#{id} (#{rows.first[:asset_symbol].upcase}, #{executed_on(rows.first)}, x#{rows.size})"
      end

      # Phase 0 refuses rather than inventing catalogue entries: the row carries
      # a symbol and nothing else, so anything created from it would be an asset
      # with no type, exchange or country.
      def resolve_assets(parsed)
        symbols = symbols_in(parsed)
        found = resolve_symbols(symbols)
        missing = symbols - found.keys
        return Failure([ :unknown_symbols, missing.sort ]) if missing.any?

        unsupported = found.values.select(&:asset_type_fixed_income?).map(&:symbol)
        return Failure([ :unsupported_asset_type, unsupported.sort ]) if unsupported.any?

        Success(found)
      end

      def symbols_in(parsed)
        parsed.map { |row| row[:asset_symbol].upcase }.uniq
      end

      def resolve_symbols(symbols) = Trading::Domain::KnownAssets.by_symbol(symbols)

      # Splits the file's figures already carry and this instance has not applied. Applied to
      # what is written here, they never run again; a holding still in the old shares cannot be mixed.
      def splits_to_record(portfolio, parsed, assets)
        named = parsed.flat_map { |row| Trading::Domain::AppliedSplits.parse(row[:splits_applied]).map { |split| split.merge(asset_id: assets.fetch(row[:asset_symbol].upcase).id) } }
                      .uniq { |split| split.values_at(:asset_id, :ex_date) }
        fresh = named.reject { |split| SplitAdjustment.exists?(split.slice(:asset_id, :ex_date)) }
        behind = fresh.select { |split| portfolio.trades.kept.joins(:position).merge(Position.open).exists?(asset_id: split[:asset_id], executed_at: ...split[:ex_date]) }
        return Success(fresh) if behind.empty?

        Failure([ :unapplied_splits, assets.values.select { |asset| behind.pluck(:asset_id).include?(asset.id) }.map(&:symbol).uniq.sort ])
      end

      # Resolved up front for every distinct pair so a missing historical rate
      # fails the batch instead of silently valuing a December trade at today's
      # rate — which is what a plain resolver call would do.
      def resolve_fx_rates(parsed)
        pairs = parsed.reject { |row| row[:fx_rate_at_execution] }.map { |row| [ currency_of(row), executed_on(row) ] }.uniq
        rates = {}
        missing = []

        pairs.each do |currency, date|
          rate = Trading::Domain::ExecutionRate.capture(currency: currency, at_date: date)
          rate ? rates[[ currency, date ]] = rate : missing << "#{currency}->#{Trading::Domain::ExecutionRate::REFERENCE} on #{date}"
        end

        missing.any? ? Failure([ :missing_fx_history, missing.sort ]) : Success(rates)
      end

      def partition_already_imported(portfolio, parsed)
        ids = parsed.filter_map { |row| row[:external_id].presence }
        taken = Trading::Domain::TradeIdentity.known(portfolio, ids)

        parsed.partition { |row| row[:external_id].blank? || taken.exclude?(row[:external_id]) }
      end

      # The preview promises what the confirm will do, so a sale that nothing
      # held or bought before it covers is refused here, not at commit.
      def refuse_oversold(portfolio, rows, assets)
        oversold = rows.group_by { |row| row[:asset_symbol].upcase }.filter_map do |symbol, asset_rows|
          position = portfolio.positions.find_by(asset: assets.fetch(symbol), status: :open)
          legs = asset_rows.map { |row| [ Time.zone.parse(row[:executed_at]), row[:side], row[:shares] ] }
          symbol if position ? position.oversold?(legs) : Position.oversold?(legs.map { |at, *rest| [ at, 0, *rest ] })
        end
        oversold.any? ? Failure([ :oversold, oversold.sort ]) : Success()
      end

      # A batch whose every row was already imported is the normal outcome of
      # confirming twice, not an error — there is simply nothing to open a
      # transaction for.
      def commit(batch, kept_promises)
        return if batch.rows.empty?

        ActiveRecord::Base.transaction do
          # A deleted trade still holds its id; uploading it again is how he gets it back.
          batch.portfolio.trades.discarded.where(external_id: batch.rows.pluck(:external_id).compact_blank).destroy_all
          batch.splits.each { |split| Trading::Domain::SplitAdjuster.new(**split).adjust! }
          batch.rows.group_by { |row| row[:asset_symbol].upcase }.each do |symbol, asset_rows|
            replay_asset(batch, batch.assets.fetch(symbol), asset_rows)
          end

          backdate_inception(batch)
          settle(batch.portfolio, kept_promises)
        end
      end

      # What was bought and sold in the same file leaves no exit to watch.
      def settle(portfolio, kept_promises)
        settled = kept_promises.all.map { |decision| SettleDecision.call(portfolio: portfolio, decision_id: decision.id, watch: false) }
        started = settled.select(&:buy?)
        portfolio.exit_prices.where(asset_id: started.map(&:asset_id), set_at: started.map(&:settled_at))
                 .where.not(asset_id: portfolio.open_positions.select(:asset_id)).destroy_all
      end

      def replay_asset(batch, asset, rows)
        position = open_position_for(batch, asset, rows)
        rows.each { |row| create_trade(batch, asset, position, row) }

        apply_share_movement(position, rows)
        position.recalculate_avg_cost!
      end

      # opened_at comes from the earliest trade, never from import day.
      def open_position_for(batch, asset, rows)
        positions = batch.portfolio.positions
        position = positions.find_by(asset: asset, status: :open) ||
                   positions.new(asset: asset, shares: 0, avg_cost: rows.first[:price_per_share], status: :open)

        earliest = Time.zone.parse(rows.first[:executed_at])
        position.opened_at = [ position.opened_at, earliest ].compact.min
        position.save!
        position
      end

      def create_trade(batch, asset, position, row)
        currency = currency_of(row)

        batch.portfolio.trades.create!(
          asset: asset,
          position: position,
          side: row[:side],
          shares: row[:shares],
          price_per_share: row[:price_per_share],
          fee: row[:fee] || 0,
          currency: currency,
          fx_rate_at_execution: rate_of(row, batch.rates),
          external_id: row[:external_id].presence,
          executed_at: Time.zone.parse(row[:executed_at])
        )
      end

      def apply_share_movement(position, rows)
        delta = rows.sum { |row| row[:side] == "buy" ? row[:shares] : -row[:shares] }
        remaining = position.shares + delta
        raise ActiveRecord::RecordInvalid, position if remaining.negative?

        if remaining.zero?
          position.update!(shares: remaining, status: :closed, closed_at: Time.current)
        else
          position.update!(shares: remaining)
        end
      end

      # RebuildSnapshots clamps to the portfolio's inception, so a portfolio
      # created after its own trades would silently drop every snapshot before
      # that date.
      def backdate_inception(batch)
        earliest = earliest_date(batch.rows)
        inception = batch.portfolio.inception_date
        return if inception && inception <= earliest

        batch.portfolio.update!(inception_date: earliest)
      end

      # Outside the transaction on purpose: a rolled-back import must not leave
      # published events or rewritten snapshots behind.
      def after_commit(batch, user)
        return if batch.rows.empty?

        earliest = earliest_date(batch.rows)
        batch.portfolio.outdate_snapshots(from: earliest)
        Trading::UseCases::RebuildSnapshots.call(portfolio: batch.portfolio, from: earliest)

        publish(Events::TradesImported.new(
          portfolio_id: batch.portfolio.id,
          user_id: user.id,
          trade_count: batch.rows.size,
          earliest_executed_on: earliest.to_s
        ))
        batch.assets.each_value { |asset| WatchExitPrices.call(asset_id: asset.id) }
      end

      def build_report(fresh, skipped, dry_run, rates, currency)
        dates = fresh.map { |row| executed_on(row) }

        {
          dry_run: dry_run,
          imported: fresh.size,
          skipped: skipped.map { |row| { asset_symbol: row[:asset_symbol], external_id: row[:external_id] } },
          invested: invested_in(fresh, rates, currency),
          currency: currency,
          symbols: fresh.map { |row| row[:asset_symbol].upcase }.uniq.sort,
          earliest_on: dates.min,
          latest_on: dates.max
        }
      end

      # Each buy at the rate of its own execution date, which resolve_fx_rates
      # has already proven exists — a batch missing any of them never gets here.
      def invested_in(rows, rates, target)
        rows.select { |row| row[:side] == "buy" }.sum do |row|
          currency = currency_of(row)
          date = executed_on(row)

          row[:shares] * row[:price_per_share] * Trading::Domain::ExecutionRate.factor(
            currency: currency, stored: rate_of(row, rates), on: date, target: target
          )
        end
      end

      def earliest_date(rows) = rows.map { |row| executed_on(row) }.min

      def rate_of(row, rates)
        currency = currency_of(row)
        Trading::Domain::ExecutionRate.capture(currency: currency, at_date: executed_on(row),
                                               override: row[:fx_rate_at_execution] || rates.fetch([ currency, executed_on(row) ]))
      end

      def currency_of(row) = row[:currency]

      def executed_on(row) = Time.zone.parse(row[:executed_at]).to_date
    end
  end
end
