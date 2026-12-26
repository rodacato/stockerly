# ADR-034 — A provider's statement is the way in, and savings are kept as monthly pictures

- **Status:** Accepted
- **Date:** 2026-12-26
- **Author:** Adrian Castillo
- **Related:** [ADR-017](./0017-python-bridge-for-yahoo-finance.md), [ADR-024](./0024-asset-ownership-by-column.md), [ADR-033](./0033-the-unit-is-a-decision.md)

---

## Context

The owner buys through Bitso, cetesdirecto and GBM. None offers him an API that lists his purchases,
and aggregators are a permanent non-goal. Each one does give a monthly document.

| Provider | Document | Movements carry an id | Way in |
|---|---|---|---|
| Bitso (shares) | Monthly statement, PDF, by email | No | Read the PDF into the common CSV |
| cetesdirecto | Monthly account statement, PDF | Yes, one folio per movement and type | Read the PDF into a monthly picture |
| GBM | Unknown until a sample exists | Unknown | The common CSV meanwhile |
| Anything else | — | — | The common CSV |

## Decision

**1. One adapter per document.** An adapter recognises its document by its text and reads it into
plain data, or refuses the whole file. It never touches the portfolio. `StatementFormats` lists them;
preview, duplicate check, privacy and saving belong to the importer. When the document also lists
what the owner held at its close, the adapter returns it and the preview points out what does not
match. It never corrects.

**2. An adapter yields one of two things.** *Trades* become the common import CSV. *Savings* become a
picture of a month: what there is, what it is worth and when each part matures.

**3. Savings are not trades.** A CETES ladder renews every week and the daily fund is bought and sold
around each movement: about fifty rows a month that answer no question of the owner's. The statement
already states every lot, matured ones included, and the money that went in and out. Loading a month
again replaces its picture, so nothing is counted twice.

**4. Trades carry no provider.** The owner has not asked for that split, and a statement's own id
already keeps its trades apart (`bitso-statement:…`). A column is added when a screen needs it.

**5. The document is never kept.** It is read in memory. Name, address, tax id, account numbers and
the file itself are never stored, logged or echoed back.

## What assumes Mexico

| Assumption | What it blocks elsewhere |
|---|---|
| `Asset::SUPPORTED_CURRENCIES` is USD and MXN | Trades in any other currency |
| `ExecutionRate::REFERENCE` is MXN | A cost basis stated in another home currency |
| CETES, the inflation series and the FIX come from Banxico | The savings comparison and the benchmark |
| Copy is es-MX only (ADR-011) | Readers of other languages |
| `LocalDay` is Mexico City | Dates near midnight |

Someone whose trades are in USD or MXN can add an adapter today. The rest are separate decisions,
and none is taken here.

## Consequences

- We ship and maintain only the documents the owner uses. A contributed one is welcome with a
  synthetic sample and its spec, and leaves when nobody can check it any more.
- A provider that changes its layout stops being readable, loudly: the file is refused.
- Savings do not enter Compras' figure in dollars. They have their own screen, in pesos.
- What happened to a scheduled charge is unknown until the next statement.
