# GitHub Workflow — Stockerly

> Operational manual for how work is tracked. **A private board is the system of record**
> ([ADR-022](../architecture/adr/0022-github-as-the-system-of-record.md), amended 2026-12-19) — no
> markdown file states what is open. Required reading before opening an issue or PR.

---

## Structure

| Element | Where |
|---|---|
| **All outstanding work, and its state** | the private `stockerly` project on [unpivotal](https://github.com/rodacato/unpivotal) |
| **Ideas and un-investigated findings** | **stories** in its Icebox — not public |
| **Work that has to be public** | GitHub Issues, each linked from its story |
| **Issue taxonomy** | labels (type, context, priority) |
| **Templates** | `.github/ISSUE_TEMPLATE/*.yml`, `.github/PULL_REQUEST_TEMPLATE.md` |
| **Reasoning, decisions, history** | `docs/` and `design/` — never issue state |

**Milestones are not sprints.** They are available for a genuine dated goal and are not created by
default. `docs/sprints/` was retired on 2026-08-28; its commit-prefix taxonomy moved to
[`CONTRIBUTING.md`](../../CONTRIBUTING.md). Retros were deleted at the pivot. If the practice ever
resumes it needs a home decided on purpose.

---

## The loop

Two lanes reach a PR. **Planned work** — a feature, an idea, debt someone decided to pay — runs the
loop below. **Maintenance found while working** — a fix, chore, docs, CI, a dependency bump — may go
straight to a PR with no story and no issue (see [the maintenance lane](#the-maintenance-lane)).

```
idea / finding ──► Story, in the Icebox
                       │   can it state the 4 filters?
                       │── no ──►  research it, or leave it there
                       ▼ yes
                   Backlog ──► Current: start
                       │   an issue, only if the work has to be public
                       ▼
                   branch ──► PR (+ the ADR, if a decision was made) ──► deliver ──► accepted
```

**Story** — lives only on the board and is invisible outside it. Where an idea goes the moment it
exists, and where a finding goes when it is real but un-investigated. It costs nothing and notifies
nobody; the alternative is an idea that lives in a chat log. **Without all four filters it is not
started.**

**Issue** — public and numbered. A story gets one only when the work has to be public. Its URL goes
at the end of the story, so nobody opens a second.

**Done** — the PR says `Closes #N` when there is an issue and names the story when there is not.
The story is delivered with the PR, and the maintainer accepts it.

### The maintenance lane

A fix, chore, docs, CI or dependency change found while working needs no story and no issue. **The
PR body is the record:** what changed, why, and how it was verified. The four-filter gate is for
planned work, not for a typo or a Dependabot bump.

The lane has one boundary: **a maintenance PR that changes behaviour a user would notice was planned
work**, and gets a story. A bug report someone filed is already an issue; its PR closes it as usual.

---

## The board

- **Where:** the `stockerly` project on [unpivotal](https://github.com/rodacato/unpivotal) · **Visibility:** private
- Private means *the board* is private. The repo is public and so is every issue on it.
- **Lists:** Icebox (not decided), Backlog (next, in order), Current (in progress).
- **States:** started, finished, delivered, accepted or rejected. A blocked story says what it waits for.

Until 2026-12-19 the board was a private GitHub Project. It is closed and keeps the finished items
with their `Severidad`, `Flow` and `Finding ID` fields. Nothing is written there.

---

## Labels

Labels are for **search and filtering**, never for state. The board owns state.

- **Type:** `feat` · `bug` · `chore` · `docs` · `refactor` · `research`
- **Context:** `ctx:trading` · `ctx:market-data` · `ctx:alerts` · `ctx:identity` · `ctx:notifications` · `ctx:admin`
- **Priority:** `P0` breaks a core JTBD · `P1` before new features · `P2` polish
- **Special:** `design` — design / visual / UX work

**Present, do not apply:** `triage`, `ready`, `blocked`, `discovery-needed` and `parallel` still
exist in `gh label list` (they mark closed issues), but each duplicates the board's state or a retired
sprint practice — a label that duplicates the board is the duplication this process removes.
`P0`'s description still says "beta-blocker", which has meant nothing since ADR-010; read it as
*breaks a core JTBD*. Bot labels (`dependencies`, `ruby`, `github_actions`) belong to Dependabot.

---

## How to open work

**An idea, or a finding you have not investigated** → a story in the Icebox. Title, and a
description with whatever evidence you have. That is the whole ritual. **A security finding stays a
story and never becomes an issue** — the repo is public; see [`SECURITY.md`](../../SECURITY.md).

**Planned Feature / Refactor / Chore / Docs** → a story that states the four filters before it is started.
If it has to be public, open its issue with the *Feature* template, which enforces them:
documented personal trigger (date + situation) · JTBD (*"When X, I want Y, so that Z"*, mapping to
one of the seven canonical or justifying a new one) · usage metric · Definition of Done. Add type,
context and priority labels.

**Bug** → the *Bug* template: what happened, what you expected, repro steps. **Never real financial
data** — the repo is public; use synthetic examples.

**Research** → the *Research* template: the open question, why it matters now, the hypothesis, and
**the criterion that closes it**. A research issue that cannot say what would end it is a reading
list, not work. Its output is a decision — an ADR, or a `Dn` in `design/DECISIONS.md` — or a
story to build. List the experts to consult from [`docs/vision/experts.md`](../vision/experts.md).
A write-up in `docs/research/` closes on its status line, which says where it went: the decision
or ADR, `Shipped`, `Discarded`, or `Reference only`.

**Maintenance found while working** → no issue; open the PR ([the maintenance lane](#the-maintenance-lane)).

---

## How to open a PR

1. **`Closes #N` in the PR body**, first sentence, when the PR resolves an issue; otherwise name
   the story. Only
   `close`/`fix`/`resolve` and their conjugations work, only on merge to the default branch. Don't
   lose the line across a rebase. A maintenance PR with no issue says instead what changed, why,
   and how it was verified.
2. Fill [the template](../../.github/PULL_REQUEST_TEMPLATE.md): what it does (why before what),
   the linked issue or the maintenance record, and the checklist — tests, Rubocop, ADR-001 (no
   prescriptive language), no fiscal additions, no co-author line, discovery card complete for a
   `feat`, an ADR for an architectural refactor. An ADR born from the work lands in the same PR.
3. Never push to `master` and never bypass branch protection. Branch with
   `git checkout -b <name> origin/master --no-track`.

---

## Commands

```bash
gh issue list --state open
gh issue view 306
```

The board is read and changed on its web page, or by an agent through its MCP server. Nothing
reconciles it with the public issues: whoever merges the PR moves the story.

---

## Common mistakes

1. **Writing what is open into a markdown file.** The defect ADR-022 exists to end. Every count
   kept by hand in this repo has been wrong; the `DECISIONS.md` tally was wrong seven times before
   it was retired. If you want a number, read the board.
2. **Starting a story that cannot state the four filters.** It stays in the Icebox. That is not a
   holding pen for work you have decided to do anyway.
3. **Duplicating a document into an issue.** Architecture goes in an ADR, design reasoning in
   `design/DECISIONS.md`, research in `docs/research/`. The issue links to it.
4. **Sensitive data in a public issue.** No amounts, account numbers, or real screenshots.
5. **A co-author or AI-attribution line** in a commit, issue or PR. See
   [`AGENTS.md`](../../AGENTS.md) — Adrian is the sole author of every artifact here.
6. **A research issue with no closure criterion.** It will never close.
7. **Assuming the board updates itself.** `Closes #N` closes the issue and leaves the story where it
   was.
8. **Reading a story as current.** A story states the world on the day it was written, and nothing
   re-measures it. So every measurable claim in a story carries what it was measured against, a
   date and a short SHA:

   ```
   > Measured 2026-09-12 against 28bb15e6 — `alert_rules` carries no urgency column.
   ```

   It does not make anyone re-measure; it makes the claim state its own age, so doubting it stops
   depending on memory. A claim with no stamp is one nobody has checked since it was typed.
   Where a story names the measurement that would settle it, run that first.

---

## References

- [ADR-022](../architecture/adr/0022-github-as-the-system-of-record.md) — why one board, and why the first attempt failed
- [Vision](../vision/README.md) · [JTBDs](../vision/jobs-to-be-done.md) · [Non-goals](../vision/non-goals.md)
- [ADR-001](../architecture/adr/0001-descriptive-not-prescriptive-language.md) — product language
- [Expert Panel](../vision/experts.md) — structured consultations
- [IDENTITY.md](../../IDENTITY.md) — the AI assistant's role and its 7 anti-patterns
