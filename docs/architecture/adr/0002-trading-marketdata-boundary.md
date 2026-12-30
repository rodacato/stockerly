# ADR-002 — Trading reads from MarketData via a formalized read API; cross-context writes flow through events

- **Status:** Accepted · amended 2026-08-27, 08-29 and 09-04 (four, in-file) · the 09-04 Alerts → Trading clause is superseded by [ADR-025](./0025-alerts-reads-trading.md)
- **Date:** 2026-05-15
- **Author:** Adrian Castillo (with synthesis from the documented expert panel — C2 Hiroto, C6 Esther, C1 Lucía)
- **Supersedes:** —
- **Related:** [Issue #33](https://github.com/rodacato/stockerly/issues/33), [Issue #59](https://github.com/rodacato/stockerly/issues/59), [ADR-0010](0010-pivot-to-self-hosted-single-user-tracker.md)

---

## Context

The 2026-05 code audit identified a Trading↔MarketData boundary violation centered in `Trading::UseCases::AssembleDashboard`. The use case reads `NewsArticle`, `Asset`, `MarketIndex`, `FearGreedReading` directly as ActiveRecord models, and invokes `MarketData::Domain::MarketSentiment.for_user(user)`. CLAUDE.md's "contexts communicate only via domain events" rule, taken literally, would forbid all of that.

After Sprint 3 closed (2026-05-15), the picture changed:

1. **The inverse leak disappeared.** `MarketData::UseCases::GeneratePortfolioInsight` invoked `Trading::Domain::ConcentrationAnalyzer`. Sprint 3 deleted the entire Phase 22 LLM layer (issue #30), so MarketData no longer reads from Trading anywhere.
2. **The remaining leak is unidirectional.** Trading reads from MarketData (dashboard composition, FX rate lookups). MarketData has no dependency on Trading.
3. **A precedent already exists.** Sprint 2 introduced `MarketData::UseCases::SearchTickers` as the documented way for Administration to read MarketData (`administration/use_cases/assets/search_ticker.rb:30`). The use-case-as-read-API pattern is in the codebase.
4. **The Trading-side FX resolver self-documented the leak.** (It was replaced by `Trading::Domain::ExecutionRate` in 2026-08-29's amendment to ADR-009; the boundary argument below is unchanged.) `fx_rate_resolver.rb:20` reads: *"Cross-context call to MarketData::Gateways::FxRatesGateway is a known leak."* That comment is the symptom: the rule exists, the codebase violates it, and the violator knows it. Either the rule is wrong, or the codebase needs aggressive refactoring.

The literal "events only" reading of CLAUDE.md is the wrong rule. Events model **state changes**; dashboards model **current state**. Forbidding cross-context reads forces every read into either (a) a duplicated read-model fed by events, or (b) a merge of the contexts. Both are heavy. Both also misread the DDD pattern: bounded contexts are about **invariants and language**, not about banning all reads.

The right framing is the DDD **customer/supplier** pattern (sometimes called "supporting subdomain"): Trading is the customer; MarketData is the supplier; the supplier exposes a stable API; the customer depends on that API, not on the supplier's internals.

### Additional factors considered

1. **Single-engineer reality.** Adrian is one developer in a 6-BC monolith. The ceremony cost of "every cross-context read needs a new use case wrapped around a 3-line ActiveRecord query" must be proportional to the team size and the actual coupling risk. Hiroto's pragmatism rule applies: *the domain defines the architecture, not the other way around.*
2. **The dashboard is a read-side composition.** It mixes user state (positions, portfolio summary) with external state (news, indices, market sentiment, fear & greed). That mix is the whole point of the dashboard; eliminating it would mean not having a dashboard.
3. **Read APIs are easier to evolve than read models.** A use case `MarketData::UseCases::RecentNews` can be swapped (e.g., add caching, change source) without touching Trading. A materialized view (option C) would require coordinated migrations.
4. **Performance is not currently a constraint.** Adrian's portfolio is ~5-15 positions; the dashboard renders in <200ms with the current `portfolio.convert` cache (Sprint 3 retro). A read model is premature optimization.
5. **The audit also flagged Administration as a non-BC** and Notifications as a library. Those are separate ADRs (ADR-004, ADR-007).[^phantom] This ADR is **scoped strictly to Trading↔MarketData**.

[^phantom]: **ADR-004 and ADR-005 were never written, and ADR-007 became something else.** See the [amendment of 2026-08-27](#amendment-2026-08-27--the-adr-numbers-this-document-reserved) at the end of this file. The three citations in this document — here, and at "waits for ADR-005", and at "Pending ADR-007" — point at nothing.

---

## Decision

**Trading may read from MarketData via a formalized read API (use cases and query objects exposed by MarketData). MarketData may not read from Trading. Cross-context writes — in either direction — flow exclusively through domain events.**

This is the DDD **customer/supplier (supporting subdomain)** pattern, applied to a single direction: Trading is the customer; MarketData is the supplier.

### Operational rules

#### ✅ Allowed

- **Trading use cases / handlers / domain services may call** `MarketData::UseCases::*` and `MarketData::Queries::*` (a `Queries::` submodule may be introduced when a read-only ActiveRecord wrapper is more honest than a full use case).
- **Trading may call** `MarketData::Domain::*` services that are **explicitly marked as part of the read API** (a YARD `@api public` tag or a comment block stating "Cross-context read API — Trading may call this"). The current `MarketSentiment.for_user` is grandfathered as read API.
- **MarketData publishes events** that Trading subscribes to (already in place: `MarketData::Events::AssetPriceUpdated`, etc.).
- **Trading publishes events** that MarketData subscribes to **only if needed** — at present, no MarketData handler depends on a Trading event, and that should remain the default.
- **FX access** stays a tolerable shared-model dependency. The FX-storage ADR this clause waited for is [ADR-009](0009-fx-history-strategy.md), and it did not move the models out of the top level — so `FxRate` and `FxRateHistory` remain shared, read directly by `Trading::Domain::ExecutionRate`. See the amendment at the foot of this ADR for why the wrapper that used to sit in front of them is gone.
- **Read-through cache pattern** — Trading may call a MarketData read API whose internal implementation refreshes its own cached AR model from a gateway. This is **not** a cross-context write: Trading reads; MarketData internally decides whether to refresh its own data before responding. The "events only for writes" rule applies to writes whose **intent crosses the boundary** (BC A asking BC B to mutate B's state for A's benefit), not to internal cache refreshes that happen as a side-effect of a read. The pattern stands; **FX is no longer an instance of it** (see the amendment).

#### ❌ Forbidden

- **Trading reading MarketData ActiveRecord models directly** (`NewsArticle.recent`, `MarketIndex.major`, `FearGreedReading.latest_*`, `Asset.where(...)` for read-side aggregation in Trading). These must route through a MarketData use case or query object.
- **MarketData reading Trading ActiveRecord models or domain services.** No `Portfolio.find`, no `Trading::Domain::*` call from `app/contexts/market_data/`.
- **MarketData reading Trading via events that carry user-specific Trading state.** Events are facts ("AssetPriceUpdated"), not state pulls.
- **Bypassing the read API by reaching into `MarketData::Gateways`** from Trading use cases. Gateways are an internal of MarketData; their stability is not guaranteed.

#### ⚠️ Gray zone (case-by-case review)

- **Trading reading top-level AR models that are conceptually MarketData's** (e.g., the current `Asset` access in `AssembleDashboard` for `trending`). At present `Asset` is autoloaded at the top level, not under `MarketData::`. Treat top-level models as the **shared kernel** — they're allowed reads but each new such case should be questioned. The right fix may be a future move of `Asset` into `MarketData::Models::Asset` (out of scope for this ADR).
- **Jobs in `app/jobs/`** call `MarketData::Gateways::*` and `MarketData::UseCases::*` directly. Jobs are top-level orchestration glue, not part of a BC; this access is OK and not subject to ADR-002.
- **`Identity::UseCases::GlobalSearch` reads `NewsArticle`.** Identity → MarketData leak. Out of ADR-002 scope; should be cleaned up under a future ADR or as part of #33's implementation if convenient.

### Rule when in doubt

> *Trading reads MarketData; MarketData does not read Trading. Both reads use the supplier's public API (use cases / queries / explicitly marked domain services), never AR models or gateways.*

---

## Consequences

### Positive

- **The leak becomes a sanctioned dependency.** The "known leak" self-documenting comments disappear; the dependency is now intentional and documented.
- **Read API stabilizes the MarketData boundary.** When MarketData evolves (e.g., adds caching, replaces a gateway, reshapes a model), Trading sees a stable interface.
- **No new BC, no merge.** Lowest ceremony option that preserves DDD intent.
- **Closes #33 path.** The implementation of #33 becomes mechanical: extract `MarketData::UseCases::RecentNews`, `TrendingAssets`, `MajorIndices`, `CurrentFearGreed` (or `Queries::`-namespaced equivalents); refactor `AssembleDashboard` to call them.
- **Compatible with the existing precedent** (`MarketData::UseCases::SearchTickers`).

### Negative

- **CLAUDE.md needs an amendment.** The "contexts communicate only via domain events" line is too absolute; it must be qualified.
- **Discipline cost.** New code in Trading that wants MarketData data must check whether a read API exists, and create one if not. This is a small but persistent overhead.
- **The "supplier API" surface grows over time.** As more Trading use cases need MarketData reads, more use cases / queries get exposed. Without curation, this surface bloats. Mitigation: every new MarketData read API requires an entry in a MarketData public-API index (deferred — open as separate issue if/when the count grows past 8-10).

### Mitigations

- **A CI check, not a periodic audit.** `bin/checks boundaries` fails a PR that adds a bare read of the other context's AR models, or a MarketData reference to `Trading::`, or a Trading reference to `MarketData::Gateways::`. What exists today is recorded in `script/checks/baseline.yml` with a reason per file, so the check is a ratchet rather than a report. See the amendment of 2026-09-04 for what it replaced.
- **Reviewer checklist.** PR review for Trading should ask: *"is this reading MarketData? if so, is it going through a use case or query, not an AR model?"*
- **The shared kernel (top-level `Asset`, `FxRate`, etc.) is explicitly out of scope.** A future ADR (TBD) can decide whether to migrate those into MarketData properly.

---

## Implementation

### Required for #33 (S05)

1. **Extract read-side use cases or queries in MarketData** (decide per case; queries when 1-line AR wrappers, use cases when there's logic):
   - `MarketData::Queries::RecentNews` — wraps `NewsArticle.recent`
   - `MarketData::Queries::TrendingAssets(limit:)` — wraps the `Asset.where(...).order(...).limit(...)` block in `AssembleDashboard:16-21`
   - `MarketData::Queries::MajorIndices` — wraps `MarketIndex.major.includes(:market_index_histories)`
   - `MarketData::Queries::CurrentFearGreed` — wraps the 4-key hash currently built in `AssembleDashboard:27-32`
2. **Refactor `Trading::UseCases::AssembleDashboard`** to call those queries. `MarketSentiment.for_user(user)` stays as-is (grandfathered as read API; add YARD comment marking it).
3. ⚠️ **Undone 2026-08-29 — see the amendment at the foot of this ADR.** Both classes named in this step are deleted; FX is read from the dated series and refreshed on a schedule instead. Kept as the record of what was decided in 2026-06. **Wrap the gateway call in the Trading-side resolver** using a new `MarketData::UseCases::EnsureFreshFxRate` (read-through cache pattern: reads the current `FxRate`, refreshes from the gateway only when stale, returns the rate). The internal write to the `FxRate` AR model is a cache update within MarketData's own ownership — **not** a cross-context write from Trading. Trading sees a read API; MarketData decides when to refresh internally. Remove the "known leak" self-documenting comment in `fx_rate_resolver.rb:20`. (This pattern is also the answer to "doesn't this violate the events-only-for-writes rule?": no, because Trading is not commanding MarketData to mutate state — it's asking MarketData for a fresh value, and MarketData internally decides how to provide it.)
4. **Remove direct `MarketData::*` references** from `app/contexts/trading/` outside of the new read API. Verify with `grep -rn "MarketData::" app/contexts/trading/`.
5. **Update CLAUDE.md** "Cross-Context Communication" section to reflect this ADR's nuance.

### Deferred (separate issues if useful)

- `Identity::UseCases::GlobalSearch` reads `NewsArticle` directly — same pattern as above; out of #33 scope.
- `Administration::UseCases::Assets::*` publishes `MarketData::Events::Asset*` — different problem (foreign-event publishing), waits for ADR-005.[^phantom]
- Top-level `Asset` and `FxRate` models — future ADR on shared kernel layout.
- Splitting `MarketData::Domain::MarketSentiment` into `Domain::*` (internal) vs `ReadApi::*` (public surface) — premature; do when the public surface grows past 5 entries.

### Pattern reference for future BC boundaries

This ADR codifies the customer/supplier pattern for **Trading → MarketData** specifically. Other BC pairs may need similar ADRs:

- **Alerts → Trading?** Alerts already reads Trading state via events (price updates trigger evaluation). May need a read API for current portfolio state when alert rules reference position-level facts (future).
- **Trading → Identity?** Currently uses associations (`user.portfolio`). The User<->Portfolio relationship is too entangled to ADR-002-ify without bigger surgery.
- **Administration → everything?** Pending ADR-007 — Administration may not be a real BC.[^phantom]

The pattern itself (read via supplier's public API, write via events) is reusable; each adopter pair gets its own ADR if non-trivial.

---

## Notes

- This ADR can be revisited if the read API surface bloats past ~10 entries (signal: maybe a real "Composition" BC is justified) or if performance forces a materialized read model.
- The decision is explicitly **pragmatic, not purist**. A strict DDD reading would object to grandfathering `MarketSentiment.for_user` as read API; a pragmatic reading recognizes that the call already works, doesn't violate any invariant, and rewriting it as a use case adds zero value.
- This ADR closes the architectural question for #33 (which can now move from `blocked` to `ready` for S05).

---

## Amendment, 2026-08-27 — the ADR numbers this document reserved

This ADR cites **ADR-004**, **ADR-005** and **ADR-007** for work it deferred. Verified against the
full repository history on 2026-08-27: **no file numbered 0003, 0004 or 0005 was ever added, on any
branch.** Those two decisions — Administration as a non-BC, and foreign-event publishing — were
never written down anywhere.

Worse than absent: **ADR-007 was later allocated to an unrelated topic**, the I18n deferral
(subsequently superseded by ADR-011). So the sentence *"Pending ADR-007 — Administration may not be
a real BC"* now points at a document about Spanish copy. Nothing was renumbered and nothing was
lost; the number was simply taken by whoever wrote next, because a reservation held in prose is not
a reservation.

**The lesson, recorded in [`../README.md`](../README.md#the-00030005-numbering-gap): cite an ADR
number only once the file exists.** Deferred work is named as deferred work or gets an issue. 0003,
0004 and 0005 are burned — never allocate them to anything, so that this document's citations stay
readable as the mistake they were rather than resolving to a stranger.

The **deferrals themselves are still open and still unwritten** as of 2026-08-27. Administration
remains a context in `app/contexts/`; `Administration::UseCases::Assets::*` still publishes
`MarketData::Events::Asset*`. Neither has been decided — only un-numbered.

One consequence this ADR listed *was* eventually honoured, though it took until 2026-08-27 to land
everywhere: the "CLAUDE.md needs an amendment" item under **Negative**. `CLAUDE.md` and
`conventions.md` were qualified; `docs/architecture/README.md` kept the absolute *"contexts
communicate only via Domain Events"* line for three months after this ADR was accepted.

---

## Amendment, 2026-08-29 — FX stops being the read-through-cache example

`EnsureFreshFxRate`, the supplier-side wrapper this ADR's Implementation section introduced, is
deleted. Nothing called it.

**How it emptied out.** ADR-009 gave FX a dated series, `FxRateHistory`, and the Trading-side
resolver read that series *first*, falling through to `EnsureFreshFxRate` only on a miss. The
[2026-08-29 amendment to ADR-009](0009-fx-history-strategy.md) then removed the fallthrough on
purpose: for a rate that is supposed to be the FIX of a specific day, refreshing a gateway and
answering with *today's* number is not a fallback, it is the bug the dated series exists to prevent.
`FxRateHistory.rate_on` already walks back to the most recent published FIX on or before the date,
which is the honest answer when a day has none. With the fallthrough gone the wrapper had no callers,
and the resolver in front of it was deleted in the same change.

**What this does to the boundary.** Trading reads `FxRateHistory` directly, as it already did through
the resolver. That is the shared-model tolerance in the Decision above, not a new leak — and the two
things this ADR actually forbids are both still true: Trading instantiates no MarketData gateway, and
it writes nothing MarketData owns. Keeping the series fresh is MarketData's own job, in
`RefreshFxRatesJob` and `SyncFxHistoryJob`, which is where a refresh belongs — on a schedule, rather
than as a side effect of somebody asking what a trade was worth.

**The pattern is not retired**, it simply has no live instance right now. A supplier read that
genuinely needs a refresh-on-miss should still be written this way. What FX demonstrated is the
narrower lesson: refresh-on-miss and *historical* accuracy pull in opposite directions, so a read that
must be dated should not have a live-refresh fallback behind it.

The live examples of the read contract are the `MarketData::Queries::*` objects — `CurrentFearGreed`,
`NotableObservations`, `PriceSeries` and the rest, each of which has a caller.

`UpcomingDividends` was named here and is gone (#542, 2026-09-04). It never had one: its consumer,
the `/positions` "próximos dividendos" panel, was deleted when Historial replaced that screen, and
Historial answers dividends from `portfolio.dividend_payments` — what was received, not what is
announced. Teaching the read contract from an unwired case is how the pattern rots.

---

## Amendment, 2026-09-04 — the shared kernel gets its decision, and one phantom citation resolves

Two of this ADR's deferrals were written down on 2026-09-04 as
[ADR-024](0024-asset-ownership-by-column.md):

- *"Top-level `Asset` and `FxRate` models — future ADR on shared kernel layout."* `Asset` is
  resolved there by column: Administration owns identity and lifecycle, MarketData owns the
  observed data. `FxRate` / `FxRateHistory` turned out not to need resolving — they have one
  writer, MarketData, and this ADR's §Allowed already tolerates Trading's read.
- *"`Administration::UseCases::Assets::*` publishes `MarketData::Events::Asset*` — waits for
  ADR-005."* ADR-005 is burned and was never going to arrive. ADR-024 answers it in the opposite
  direction from the one the audit assumed: the events are catalogue lifecycle facts, so they moved
  to `Administration::Events::` to join their publisher, rather than the publisher moving to join
  them.

**This ADR's Gray-zone clause is not retired.** ADR-024 governs *writes* only. Reading `Asset` from
any context stays sanctioned exactly as written above; the guess in that clause — *"the right fix
may be a future move of `Asset` into `MarketData::Models::Asset`"* — is the option ADR-024 measured
at ~35–40 files and rejected.

---

## Amendment, 2026-09-04 — the boundary gets a check, and `audit-entropy.sh` is deleted

The Mitigations section above proposed extending `script/audit-entropy.sh` to count direct AR
reads across the boundary. It was never extended, and [issue #540](https://github.com/rodacato/stockerly/issues/540)
measured what it was doing instead: **nothing invoked it** — no workflow, no `bin/` script, no Rake
task, no git hook — and its cross-context metric matched *namespaced* constants, so the leak shape
this ADR actually names (`MarketIndex.major`, `FearGreedReading.latest_*`, `TechnicalObservation`,
all bare) was invisible to it. On `master` it reported 6 hits, every one of them a
`MarketData::Domain::*` call this ADR sanctions.

A file in the tree implies a guard. That one was a report nobody read, measuring a shape nobody
leaks, and it is deleted.

What replaces it is narrower on purpose: **`script/checks/boundaries.rb`, run by `bin/checks` in
CI**, enforces this ADR's decision and only this ADR's decision —

- Trading must not name an AR model MarketData owns, and MarketData must not name one Trading owns;
- MarketData must not reference `Trading::` at all;
- Trading must not reach into `MarketData::Gateways::`.

Identity reading `NewsArticle`, Alerts reading `MarketHoliday`, and MarketData reading `Integration`
are cross-context too, and this ADR's §Deferred says none of them has been decided. They are left
out rather than enforced by a script's opinion — a check that invents policy is worse than no check.

**Three pre-existing violations were found and recorded**, in `script/checks/baseline.yml`:
`MarketData::UseCases::NotifyApproachingEarnings` reads `WatchlistItem` and `Position` to find who
is watching an earnings date — the one direction this ADR calls absolute — and
`Trading::Handlers::AdjustPositionsOnSplit` reads `StockSplit`. The baseline is a ratchet, not an
amnesty: exceeding a file's recorded count fails the build, and a row the code has fallen below is
reported as stale.

---

## Amendment, 2026-09-04 — an event carries the facts, not a key into the publisher's table

`Trading::Events::SplitDetected` used to carry `stock_split_id`, and
`Trading::Handlers::AdjustPositionsOnSplit` resolved it against `StockSplit` — a corporate-action
row MarketData owns. `bin/checks boundaries` found it the day the check landed, and it was the
convention's only baseline row.

The id is the whole problem. `SyncSplitsJob` writes the row, publishes the id, and the handler runs
**asynchronously** through `ProcessEventJob`, so between publish and consume the row can change or
disappear — and the handler reads whatever it finds then, not what was detected. An event is a fact
that already happened; a fact does not need a lookup to be true.

**So the event carries the split: `asset_id`, `ex_date`, `ratio_from`, `ratio_to`.** The handler
adjusts from the payload alone and names no MarketData constant. The `boundaries` baseline is now
empty.

**This is a rule, not a one-off.** A cross-context event carries the facts its subscribers act on.
Passing a primary key makes every subscriber a reader of the publisher's tables, which is the
dependency the read API exists to route — and it re-opens a window the event was supposed to close.
Where a payload would be genuinely large, the answer is a narrower event, not an id.

### What it cost, and why the cheaper answer was refused

Idempotency was the catch. `#503` made a Mission Control retry safe by writing `applied_at` on the
split row — Trading's bookkeeping, kept on MarketData's table. The cheap fix was to declare
`stock_splits` co-owned by column, which is the vocabulary [ADR-024](./0024-asset-ownership-by-column.md)
already supplies. It was refused twice over: it re-opens a kernel ADR-024 closed at one entry the
same day, and it leaves the handler resolving a row it does not own, which is the finding.

Instead the marker moved to Trading: `split_adjustments`, one row per `(asset_id, ex_date)` with a
unique index. `Trading::Domain::SplitAdjuster` inserts it first, inside the same transaction as the
rewrites it authorises, so the index — not a lock and not a read-then-write — is what makes a second
delivery a no-op, and a failure halfway rolls the marker back with the numbers. `applied_at` is
dropped, backfilled into the new table by the migration.

**One in-flight risk, accepted.** A `ProcessEventJob` enqueued before this deploy carries
`stock_split_id` and none of the facts. The handler returns without adjusting rather than
misreading the payload, and `SyncSplitsJob` will not re-detect that split — it publishes only for a
row it just created. The exposure is a job queued in the seconds around a deploy of a sync that runs
daily on one instance; the alternative is keeping the id the amendment exists to remove.

**Updated 2026-12-29.** `SyncSplitsJob` also asks for the assets he only follows, whose split is
stored without an event. It publishes a split of a holding until `split_adjustments` has it, so one
found before the purchase, or whose event was lost, is still applied. A trade or an import applies the
known ones at once: `Trading::Handlers::ApplyKnownSplits` reads them through `MarketData::Queries::KnownSplits`.

---

## Amendment, 2026-09-04 — the two Alerts pairs, measured and declared

The "Pattern reference for future BC boundaries" above asked whether **Alerts → Trading** needed a
read API, and [ADR-024](./0024-asset-ownership-by-column.md) left **Alerts → MarketData** open as
BND-13's other half. Enumerating what Alerts actually references answers both. Measured across the
17 files under `app/contexts/alerts/` on 2026-09-04:

| Referenced from Alerts | What it is |
|---|---|
| `AlertRule`, `AlertEvent` | Alerts' own models |
| `Asset` | shared by ADR-024 clause 4 — reading it is not a crossing |
| `MarketData::Queries::PriceSeries`, `MarketData::Queries::MarketCalendar` | the supplier's read API, exactly as the Decision above prescribes |
| `MarketData::Domain::DayChange.from_closes` | a domain service carrying `@api public — read by Alerts (ADR-002 read API)` |
| `Notifications::UseCases::CreateNotification` | Notifications' sole writer, called as ADR-024's row for `Notification` describes |

That is the whole list. No other model constant, and no other context's namespace, appears anywhere
in Alerts.

**Alerts → Trading is declared out of scope: the dependency does not exist.** No Trading model and
no `Trading::` reference occurs in the context. Alert rules key on `asset_symbol`, never on a
position, so there is nothing for a Trading read API to serve. A rule written for a dependency that
does not exist is an opinion, and it would be the widening this issue's negative criterion forbids.

> ⚠️ **This paragraph is superseded by [ADR-025](./0025-alerts-reads-trading.md), 2026-09-12.** The
> dependency now exists: `ALR-2` proposes rules from what the owner holds, which needs a holdings
> read. Everything above stays true of how a rule is **evaluated** — rules still key on
> `asset_symbol` and the evaluator still needs no position. What changed is that a second consumer
> appeared, so the pair is declared there and holdings cross as plain data rather than as `Position`
> records.

**Alerts → MarketData is a customer/supplier pair on the same terms as Trading → MarketData**, and
it already runs on them. Nothing needed building: the `MarketHoliday` read went through
`MarketData::Queries::MarketCalendar` (#549), the `Notification` dedup went through
`Notifications::Queries::AlreadySent` in the same wave, and `DayChange` was marked read API when
Alerts began calling it. The finding was that no ADR said so — not that the code was wrong. This
paragraph is what was missing, and it is what should stop the next audit re-raising BND-13.

**What is still unenforced, deliberately.** `bin/checks boundaries` enforces one pair,
Trading↔MarketData. Extending it to Alerts is permitted by this amendment and would land green
today, since Alerts names no foreign model — but that is a change to the check, not to the
boundary, so it is left as an option rather than folded into the decision.

**Identity is not covered here.** The Gray zone above cites `Identity::UseCases::GlobalSearch`
reading `NewsArticle`; that read no longer exists. What Identity does reach for is
`Integration` and `MarketIndex` in `CreateFirstAdmin` — the first-boot leak ADR-024 records as
BND-02 and tracks separately. This amendment declares the two Alerts pairs and nothing else.
