# ADR-033 — The unit of the product is a decision, not a metric

- **Status:** Accepted
- **Date:** 2026-12-26
- **Author:** Adrian Castillo
- **Related:** [ADR-001](./0001-descriptive-not-prescriptive-language.md), [ADR-013](./0013-action-labels-on-persisted-observations.md), [ADR-023](./0023-a-missing-rate-absents-the-figure.md), [ADR-029](./0029-evolve-in-place-rather-than-rewrite.md), [ADR-031](./0031-the-assistant-is-an-invoked-surface.md)

---

## Context

The 2.0 shipped a tracker whose figures are right and whose only user does not feel like opening it.
In his words, 2026-12-25: it says nothing new, he does not know what to do with it, and it feels
heavy. The home held about 55 figures. He still made his purchases in the broker's app, and none of
them has a reason written down. He also holds because he does not know how to leave, not always
because he chose to stay.

A clickable prototype of six screens, built around deciding instead of measuring, was the first
version he called less overwhelming.

## Decision

**1. The unit is a decision.** A screen earns its place by helping the owner keep, sell or buy
something, or by saying that today there is nothing to do. A figure that changes no decision does
not ship on a main screen.

**2. The owner writes the reason and the exit; the app keeps them and brings them back.** It never
proposes an exit price, a reason or an asset. "No sé" is a valid reason.

**3. An exit price belongs to the holding, not to the decision that set it.** At most one below and
one above. Hanging them from a decision lost them silently in the prototype whenever that decision
was closed, corrected or replaced. Splits adjust them together with the trades.

**4. A crossed price stays pending until it is answered**, even if the price recovers. A stale price
declares nothing: the app says it does not know, which is ADR-023 applied to calm.

**5. The past is shown without grading it.** A decision may be read next to what happened since, with
the reasoning and the result kept apart. No scores, no streaks.

**6. Statements of the providers the owner uses may have their own reader** (Bitso, cetesdirecto,
GBM), an exception to the "per-broker parsers" non-goal. Each one only turns a statement into the
common import rows. The file is never stored, nor is any personal data in it.

**7. The code base stays.** New screens over the existing prices, positions, alerts and jobs, as
ADR-029 says. Screens the new direction does not use are deleted in the last phase, not before.

ADR-001 holds in full: the verb is the owner's. The action labels of ADR-013 do not appear on the new
screens; whether they are deleted is settled in the last phase.

## Alternatives considered

**Keep the tracker and polish it.** The figures were never the problem, and one more block on a
screen with 55 figures makes it worse.

**Start over on a clean repository.** Tempting after a redesign, but the parts that are hard to get
right (exchange rates at trade date, splits, provider fallbacks) are the ones that stay.

**Suggest exits, such as a trailing stop.** It would answer "when do I leave?" fastest, and it would
be advice.

## Risks

- **The strongest objection: one person's prototype is thin evidence.** Everyone else who walked it
  was simulated. Each phase is therefore used in production before the next one starts, and a phase
  that is not used stops the plan.
- A watched price reads as a promise. If the price source or the push fails, silence looks like calm.
  That is why staleness is always said.
- Writing down an exit can push someone to act on noise. The answer screen allows waiting, once, and
  shows what waiting may cost.
- A statement reader breaks when the provider changes its layout. It must refuse the file, never guess.

## Consequences

- Trading gains the exits and the decision journal, and watches its own exits: the rules in Alerts
  keep their own evaluator and know nothing about them.
- `docs/vision/README.md`, `non-goals.md` and `jobs-to-be-done.md` change in the same commit.
- MCP, a public API and more providers wait for a real use.

## Amendment, 2026-12-27 — the screens it left behind are gone

Panorama, Señales, Descubrir, Tu plan, Consolidado, Activos and Historial were deleted, as point 7
announced. Their addresses redirect to Hoy, Compras or Ajustes.

- **What was lost on purpose:** the comparison with the IPC and with having held, the split by asset
  type, the mood gauges, the thematic baskets, and the comparison of the holdings with a written plan.
- **What stayed:** no table was dropped. The trend scores and the written plan keep their rows, and the
  plan travels in the backup. The assistant still reads the recent signals.
- **ADR-013's labels** remain only on the numbers page and in what the assistant reads.
- **Reglas went the same day**, with its engine: the owner had no rule. Exit prices cover the price; day
  change, RSI, volume, ex-dividend dates, CETES auctions and BMV holidays no longer announce anything.
  The rows of rules and what they announced stay in their tables. With no Alerts context left, ADR-025
  has nothing to apply to, and the notice preferences belong to Notifications.
