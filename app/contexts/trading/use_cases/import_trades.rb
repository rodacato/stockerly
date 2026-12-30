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
      Batch = Data.define(:portfolio, :choices, :assets, :rates, :splits) do
        def rows = choices.added.map(&:first)
        def changed = rows + choices.corrected.map(&:first)
      end

      # `choices` is what he answered about each doubtful line, by its key.
      def call(user:, rows:, dry_run: true, skip_unknown: false, choices: {})
        portfolio = user.portfolio
        return Failure([ :not_found, "Portfolio not found" ]) unless portfolio

        parsed = yield validate_rows(rows)
        yield reject_repeated_ids(parsed)
        parsed, dropped = drop_unknown(parsed) if skip_unknown
        assets = yield resolve_assets(parsed)
        parsed = Trading::Domain::RowsInTodaysShares.call(parsed, assets)
        rates  = rates_for(parsed)
        yield refuse_unstated_cost(parsed, assets, rates)

        splits = yield splits_to_record(portfolio, parsed, assets)
        fresh, skipped = partition_already_imported(portfolio, parsed)
        lines = Trading::Domain::ImportLines.call(portfolio: portfolio, rows: fresh, assets: assets, file_ids: parsed.pluck(:external_id).to_set)
        report = { dropped: dropped || {}, lines: lines }
        if dry_run
          yield refuse_oversold(Trading::Domain::HoldingAfterImport.all(portfolio: portfolio, assets: assets, rows: fresh.zip(lines).select { |_, line| settled(lines).include?(line) }.map(&:first)))
          return Success(build_report(fresh, skipped, dry_run, rates, user.preferred_currency).merge(report, kept_promises: kept_promises(portfolio, lines, lines.reject(&:doubtful?))))
        end

        batch = Batch.new(portfolio: portfolio, choices: Trading::Domain::ImportChoices.new(fresh, lines, choices), assets: assets, rates: rates, splits: splits)
        yield refuse_undecided(batch.choices)
        promises = kept_promises(portfolio, lines, batch.choices.added.map(&:last))
        yield commit(batch, promises)
        after_commit(batch, user)

        Success(build_report(batch.rows, skipped, dry_run, rates, user.preferred_currency).merge(report, kept_promises: promises, corrected: batch.choices.corrected.size))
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
        results = rows.each_with_index.map { |row, index| [ row[:line] || (index + 1), contract.call(row) ] }
        invalid = results.reject { |_, result| result.success? }

        return Failure([ :invalid_rows, invalid.map { |number, result| { row: number, errors: result.errors.to_h } } ]) if invalid.any?

        Success(results.map { |number, result| result.to_h.merge(line: number) }.sort_by { |row| row[:executed_at] })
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

      # Today's rate never stands in for a missing one: it stays empty until FillMissingRates finds it.
      def rates_for(parsed)
        parsed.reject { |row| row[:fx_rate_at_execution] }.map { |row| [ currency_of(row), executed_on(row) ] }.uniq
              .index_with { |currency, date| Trading::Domain::ExecutionRate.capture(currency: currency, at_date: date) }
      end

      # Paid in another currency, the cost is stated in the asset's, and that needs both rates.
      def refuse_unstated_cost(parsed, assets, rates)
        missing = parsed.filter_map do |row|
          asset, date = assets.fetch(row[:asset_symbol].upcase), executed_on(row)
          next if currency_of(row) == asset.currency
          next if rate_of(row, rates) && Trading::Domain::ExecutionRate.capture(currency: asset.currency, at_date: date)

          "#{asset.symbol} #{I18n.l(date)}"
        end
        missing.any? ? Failure([ :missing_fx_history, missing.uniq.sort ]) : Success()
      end

      def partition_already_imported(portfolio, parsed)
        ids = parsed.filter_map { |row| row[:external_id].presence }
        taken = Trading::Domain::TradeIdentity.known(portfolio, ids)

        parsed.partition { |row| row[:external_id].blank? || taken.exclude?(row[:external_id]) }
      end

      def kept_promises(portfolio, lines, saved) = Trading::Domain::KeptPromises.new(portfolio, lines, saved: saved).all

      def refuse_undecided(choices)
        choices.undecided.any? ? Failure([ :undecided, choices.undecided.map(&:key) ]) : Success()
      end

      # While a trade of an asset is in doubt, what it leaves held is too: nothing of it is refused
      # before he answers.
      def settled(lines)
        doubted = lines.select(&:doubtful?).map(&:asset)
        lines.reject { |line| doubted.include?(line.asset) }
      end

      # The preview promises what the confirm will do, so a sale that nothing
      # held or bought before it covers is refused here, not at commit.
      def refuse_oversold(holdings)
        by_asset = holdings.group_by(&:asset)
        # Two holdings of one asset cannot both stay open.
        refused = by_asset.select { |_, all| all.any?(&:impossible?) || (all.many? && all.reject(&:even?).many?) }
        refused.any? ? Failure([ :oversold, refused.keys.map(&:symbol).sort ]) : Success()
      end

      # A batch whose every row was already imported, or left as it was, has nothing to write.
      def commit(batch, kept_promises)
        return Success() if batch.changed.empty?

        yield refuse_correcting_across_splits(batch)
        holdings = Trading::Domain::HoldingAfterImport.all(portfolio: batch.portfolio, assets: batch.assets, rows: batch.rows, corrected: batch.choices.corrected)
        refuse_oversold(holdings).fmap { write(batch, holdings, kept_promises) }
      end

      # The split would rewrite his trade under the correction.
      def refuse_correcting_across_splits(batch)
        split = batch.splits.pluck(:asset_id)
        crossed = batch.choices.corrected.map { |_, line| line.asset }.uniq.select { |asset| split.include?(asset.id) }
        crossed.any? ? Failure([ :unapplied_splits, crossed.map(&:symbol).sort ]) : Success()
      end

      def write(batch, holdings, kept_promises)
        ActiveRecord::Base.transaction do
          # A deleted trade still holds its id; uploading it again is how he gets it back.
          batch.portfolio.trades.discarded.where(external_id: batch.rows.pluck(:external_id).compact_blank).destroy_all
          batch.splits.each { |split| Trading::Domain::SplitAdjuster.new(**split).adjust! }
          batch.choices.corrected.each { |row, line| correct(line.match, row, batch.rates) }
          holdings.each { |holding| replay(batch, holding) }

          batch.portfolio.started_by(earliest_date(batch.changed))
          settle(batch.portfolio, kept_promises)
        end
      end

      # The day and the identity stay his, and so does a rate he may have typed.
      def correct(trade, row, rates)
        same_currency = trade.currency == currency_of(row)
        kept_rate = trade.fx_rate_at_execution if same_currency && row[:fx_rate_at_execution].nil?
        trade.update!(shares: row[:shares], price_per_share: row[:price_per_share], total_amount: row[:shares] * row[:price_per_share],
                      fee: row[:fee] || (same_currency ? trade.fee : 0), currency: currency_of(row), fx_rate_at_execution: kept_rate || rate_of(row, rates))
        AuditLog.create!(user_id: trade.portfolio.user_id, action: "trade_updated", auditable: trade, changes_data: trade.saved_changes.except("updated_at").transform_values(&:first).to_json)
      end

      # What was bought and sold in the same file leaves no exit to watch.
      def settle(portfolio, kept_promises)
        settled = kept_promises.map { |decision| SettleDecision.call(portfolio: portfolio, decision_id: decision.id, watch: false) }
        started = settled.select(&:buy?)
        portfolio.exit_prices.where(asset_id: started.map(&:asset_id), set_at: started.map(&:settled_at))
                 .where.not(asset_id: portfolio.open_positions.select(:asset_id)).destroy_all
      end

      def replay(batch, holding)
        position = holding.rows.any? ? position_for(batch, holding) : holding.position.reload
        holding.rows.each { |row| create_trade(batch, holding.asset, position, row) }
        holding.settle!(position)
      end

      # opened_at comes from the earliest trade, never from import day.
      def position_for(batch, holding)
        first = holding.rows.first
        position = holding.position&.reload || batch.portfolio.positions.new(asset: holding.asset, shares: 0, avg_cost: first[:price_per_share], status: :open)
        position.opened_at = [ position.opened_at, Time.zone.parse(first[:executed_at]) ].compact.min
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

      # Outside the transaction on purpose: a rolled-back import must not leave
      # published events or rewritten snapshots behind.
      def after_commit(batch, user)
        return if batch.changed.empty?

        earliest = [ earliest_date(batch.changed), *batch.choices.corrected.map { |_, line| line.match.executed_at.to_date } ].min
        batch.portfolio.outdate_snapshots(from: earliest)
        # A split the file names may have restated trades from before it.
        earliest = [ earliest, (batch.portfolio.snapshots.where(outdated: true).minimum(:date) if batch.splits.any?) ].compact.min
        Trading::UseCases::RebuildSnapshots.call(portfolio: batch.portfolio, from: earliest)

        publish(Events::TradesImported.new(
          portfolio_id: batch.portfolio.id,
          user_id: user.id,
          trade_count: batch.changed.size,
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
          invested: Trading::Domain::FxDegradation.new.figure { invested_in(fresh, rates, currency) },
          unrated: fresh.count { |row| rate_of(row, rates).nil? },
          currency: currency,
          symbols: fresh.map { |row| row[:asset_symbol].upcase }.uniq.sort,
          earliest_on: dates.min,
          latest_on: dates.max
        }
      end

      # Each buy at the rate of its own execution date.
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
