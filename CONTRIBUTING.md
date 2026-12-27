# Contributing to Stockerly

Thank you for your interest in contributing! Stockerly is 100% open source and welcomes contributions of all kinds: bug fixes, features, documentation, and testing.

## Getting Started

### Option 1: Devcontainer (Recommended)

1. Fork the repository
2. Clone your fork
3. Open in VS Code and select **"Reopen in Container"** (or launch in GitHub Codespaces)
4. The `postCreateCommand` script installs dependencies, creates the database, and runs migrations automatically
5. For credentials — git over SSH, `gh`, deploy tooling — see [.devcontainer/README.md](.devcontainer/README.md)

### Option 2: Manual Setup

1. Fork the repository
2. Clone your fork
3. Install dependencies and prepare the databases:
   ```bash
   bin/setup --skip-server
   ```

Requirements and troubleshooting for both paths are in [GETTING_STARTED.md](GETTING_STARTED.md).

## Development

### Running the App

```bash
bin/dev                # Rails server + Tailwind CSS watcher
```

Visit `http://localhost:4100` (`Procfile.dev` binds 4100, not Rails' default 3000). The seeds
create four demo users, all non-admin; sign in as `demo@stockerly.com` / `password123`. See
[GETTING_STARTED.md](GETTING_STARTED.md) for how to reach the Setup Wizard or get an admin.

### Running Tests

```bash
bundle exec rspec                                    # Full suite
bin/rspec-parallel                                   # Full suite, one process per CPU, as GitHub runs it
bundle exec rspec spec/contexts/trading/             # One context
bundle exec rspec spec/contexts/trading/use_cases/execute_trade_spec.rb      # One file
bundle exec rspec spec/contexts/trading/use_cases/execute_trade_spec.rb:15   # One example
```

### Linting & Security

```bash
bin/rubocop           # Linting (auto-correct with -A)
bin/ci                # local pipeline, steps in config/ci.rb
```

**`bin/ci` does not run the tests.** `config/ci.rb` declares no RSpec step, so run
`bundle exec rspec` yourself alongside it. (The GitHub Actions workflow
`.github/workflows/ci.yml` is a different pipeline and *does* run RSpec — plus
`i18n-tasks health`, which fails on missing, unused, or unnormalized locale keys.)

### Background Jobs

```bash
bin/jobs              # Starts Solid Queue worker
```

### Databases and git worktrees

Database names are derived from the directory the checkout lives in, so every git worktree gets
its own set and none of them can corrupt another's. `/workspaces/stockerly` uses
`stockerly_development` and `stockerly_test`; a worktree at `.claude/worktrees/486` uses
`stockerly__486_development` and `stockerly__486_test`. Nothing needs editing — `Stockerly::Checkout`
reads the directory name and the main checkout the worktree points at, and `DATABASE_PREFIX`
overrides it — which is also the answer if two checkouts ever sit in directories that share a name.

The devcontainer mounts only this repository, so a worktree has to sit inside the checkout, in a
gitignored directory, to exist in the container. The examples use `.claude/worktrees/`, where Claude
Code already creates its own. Git records a worktree by absolute path, so work it from the side that
created it: one made in the container is not a repository from the host, and a `git worktree prune`
on the host deletes its metadata. Don't pass `--relative-paths` — `Stockerly::Checkout` expects the
absolute path, and the extension it sets makes Git older than 2.48 refuse the whole repository.

This matters because worktrees otherwise share one Postgres: a migration run in one changes the
schema every other one reads, and two suites on different branches purge and reload the same test
database in a loop (#486).

```bash
git worktree add .claude/worktrees/486 -b chore/my-branch origin/master --no-track
cd .claude/worktrees/486
bin/rails db:prepare            # creates this worktree's databases; migrate and test freely
bin/rails tailwindcss:build     # the build is gitignored, and the js: true specs need it
```

When you are done with a worktree, drop its databases before removing the directory — otherwise
they stay on the server under a name that no longer means anything:

```bash
bin/rails db:drop                        # from inside the worktree
cd /workspaces/stockerly && git worktree remove .claude/worktrees/486
```

If you forgot, the databases can still be found and removed from any checkout:

```bash
bin/rails db:worktrees          # every group on this server, and the worktree it belongs to
bin/rails db:worktrees:prune    # drops the groups whose worktree is gone (FORCE=1 skips the prompt)
```

`prune` only ever considers databases named after this repository's checkouts, never drops a
prefix that `git worktree list` still reports, and stops rather than guessing if git cannot answer.

## Project Architecture

Stockerly uses **DDD + Hexagonal Architecture**. Code is organized by bounded context, not by technical layer:

```
app/contexts/{context}/
├── contracts/     # Input validation (Dry::Validation)
├── domain/        # Pure business logic
├── events/        # Immutable domain events (Dry::Struct)
├── gateways/      # HTTP adapters (Market Data only)
├── handlers/      # Event reaction logic
└── use_cases/     # Orchestration (Dry::Monads Success/Failure)
```

### Key Patterns

- **Use Cases** inherit from `ApplicationUseCase` and return `Success`/`Failure` monads
- **Contracts** validate all input at system boundaries
- **Events** enable cross-context communication (no direct imports between contexts)
- **Controllers** are thin: delegate to Use Cases and pattern-match on results

See [CLAUDE.md](CLAUDE.md) for the complete architecture reference.

## Where work comes from

**A private board is the system of record** ([ADR-022](docs/architecture/adr/0022-github-as-the-system-of-record.md),
amended 2026-12-19).
No markdown file in this repo states what is open — the maintainer's private board holds every
outstanding item, and planned work gets a public issue when it has to be done in the open.
[`docs/ops/github-workflow.md`](docs/ops/github-workflow.md) is the operational manual and is
required reading before opening an issue or a PR.

A feature needs all four filters before it is built: a documented personal trigger, a
JTBD, a usage metric, and a Definition of Done. Without them it stays in the board's Icebox. The
issue templates in [`.github/ISSUE_TEMPLATE/`](.github/ISSUE_TEMPLATE/) enforce this.

Maintenance found while working — a fix, chore, docs, CI, a dependency bump — skips the board and
the issue and goes straight to a PR, whose body is the record. A change a user would notice is
planned work, not maintenance, and gets a story.

## Making Changes

1. Create a branch from the latest `master`:
   ```bash
   git fetch origin
   git checkout -b feat/your-change origin/master --no-track
   ```

   `--no-track` matters: without it the new branch's upstream becomes `origin/master`, and a later
   `git push -u origin <branch>` resolves against that upstream and pushes straight to `master`,
   bypassing branch protection. Push with an explicit refspec — `git push -u origin <branch>:<branch>`.

   Branch prefixes mirror the commit prefixes below: `feat/`, `fix/`, `chore/`, `docs/`,
   `refactor/`, `test/`.

2. Write your code with tests:
   - Use Case specs go in `spec/contexts/{context}/use_cases/`
   - Contract specs go in `spec/contexts/{context}/contracts/`
   - Request specs go in `spec/requests/`
   - System specs go in `spec/system/`

3. Run the full check — both commands, since `bin/ci` has no test step:
   ```bash
   bin/ci
   bundle exec rspec
   ```

4. Commit with a clear message and push the branch with an explicit refspec:
   ```bash
   git push -u origin feat/your-change:feat/your-change
   ```

5. Open a Pull Request against `master`. **Its body must carry `Closes #N`** (or `Fixes #N` /
   `Resolves #N`) for every issue it resolves — that keyword is the only thing that closes an
   issue on merge, and a missed one leaves the issue open after its work shipped. A maintenance PR
   with no issue says instead what changed, why, and how it was verified.

6. If the change is visual, say which artboard in [`design/exports/`](design/exports/) it
   implements, or re-export the artboard if the design moved. The design system in
   [`design/`](design/) is the source of truth for what a screen should look like.

## Commit Messages

Stockerly uses [Conventional Commits](https://www.conventionalcommits.org/). The prefix is not
decoration: `script/release_changelog.rb` reads it to write the `CHANGELOG.md` entry for a release,
so a subject without one lands in the run summary's list of commits the entry does not carry, for
somebody to paste in by hand.

```
<type>(<scope>): <description>

[optional body]
```

| Type | For | Changelog section |
|---|---|---|
| `feat` | new functionality | Added |
| `fix` | bug fix | Fixed |
| `perf` | measured improvement | Changed |
| `refactor` | internal change, same behaviour | Changed |
| `style` | formatting only, no behaviour change | Changed |
| `docs` | documentation only | Documentation |
| `chore` | maintenance, dependencies, tooling | Maintenance |
| `test` | tests only | Testing |
| `ci` | workflows and CI config | CI |
| `design` | a `.pen` file or an export | — its history is the flow's `Log` frame |

`<scope>` is optional and is normally the bounded context the change lands in — `trading`,
`market-data`, `alerts`, `identity`, `notifications`, `admin` — or the surface it touches
(`deps`, `design`, `kit`).

**Breaking changes.** Append `!` to the type. That marker, and only that marker, is what puts a
line under **Breaking Changes** in the release notes:

```
feat(trading)!: store cost basis in the trade's own currency
```

**The rest.** Imperative mood ("Add feature", not "Added feature"), first line under 70
characters including the prefix, one commit per logical change, and no `Co-Authored-By` line or AI
attribution anywhere in the message. Reference the issue when the item has a number —
`feat(trading): capture FX at execution [#27]` — which a story without an issue does not
([docs/ops/github-workflow.md](docs/ops/github-workflow.md)).

Examples:

```
feat(alerts): detect a volume spike against the 5-day average

Evaluate the volume_spike condition by comparing current volume against
the 5-day average multiplied by the configured threshold.

fix(trading): stop signing a position closed at cost

chore(deps): bump simplecov from 1.2.0 to 1.3.0
```

### What feeds the release

You never edit `lib/stockerly/version.rb` or the entries in `CHANGELOG.md`: the Release workflow
bumps the version and writes each entry from the commit prefixes above, so a good subject is your
changelog line. A commit without a conventional prefix is left out of the entry.

One exception, and it is the only time a pull request touches that file: if your change needs an
operator to do something on upgrade — a migration that rewrites data, a new variable or secret, a
behaviour that changes — add a line under `## [Unreleased]` in `CHANGELOG.md` in the same PR. The
release moves it to the top of its entry.

How a release is cut is [RELEASING.md](RELEASING.md).

## Code Conventions

- **Language:** Code, comments, commits, issues, PRs and everything under `docs/` in **English**
  — including routes (`/dashboard`, `/tracked`, `/alerts`). Everything the user reads is **es-MX**
- **Copy goes through I18n:** user-facing strings live in `config/locales/es-MX.yml` behind lazy
  lookups (`t(".key")`), managed with `i18n-tasks` — CI runs `i18n-tasks health` and fails on
  missing, unused or unnormalized keys. Single locale; a second one is not a goal
  ([ADR-011](docs/architecture/adr/0011-adopt-i18n-for-the-2.0-redesign.md), superseding ADR-007).
  Hardcoded es-MX in a view the 2.0 redesign has not reached yet is expected, not a defect
- **Descriptive, never prescriptive:** Stockerly reports what it observes; it does not tell the
  user what to do ([ADR-001](docs/architecture/adr/0001-descriptive-not-prescriptive-language.md))
- **Style:** Follow existing patterns — run `bin/rubocop` to verify
- **Testing:** Every Use Case and Contract should have specs
- **No over-engineering:** Only implement what's needed. See the [working principles](IDENTITY.md#working-principles)
- **No Devise:** Auth uses `has_secure_password`, with TOTP and recovery codes for the second
  factor ([ADR-018](docs/architecture/adr/0018-totp-with-recovery-codes.md))
- **No Ransack:** Search uses ActiveRecord scopes with ILIKE

## Reading another provider's statement

The common CSV on the import screen works for any broker. Add an adapter only for a document you
receive yourself and can check ([ADR-034](docs/architecture/adr/0034-a-statement-is-the-way-in.md)).

1. Write one class in `app/contexts/trading/domain/`, like `BitsoStatement`. `matches?(text)` says
   whether the document is yours; `trades(text)` returns its trades. The text arrives already
   extracted from the PDF, laid out as printed. If it lists what you held at its close,
   `holdings(text)` returns shares by symbol and `closes_on(text)` the date; otherwise `nil`.
2. Refuse, never skip: a line that looks like a movement and cannot be read raises
   `StatementFormats::Unreadable`. Check what the document lets you check, such as shares by price
   against the printed amount.
3. Add it to `StatementFormats::ALL`.
4. Add a **synthetic** sample to its spec: invented person, account and amounts. A real statement
   never enters the repository, an issue or a pull request.

`BitsoStatement` is that recipe followed once: it is recognised by its title, each "Trade Entry" line
becomes a trade, and the importer does the preview, the duplicate check and the saving.

## Security

Before committing, verify that you are **not** including:

- API keys, tokens, or passwords
- `config/master.key` or any `*.key` files
- `.env` files with real values
- Private SSH keys

Install local git hooks to catch accidental leaks:

```bash
bin/setup-hooks
```

See [SECURITY.md](SECURITY.md) for the full security policy and vulnerability reporting.

## Questions?

- Open an [issue](https://github.com/rodacato/stockerly/issues) for bugs or feature requests
- How work is tracked: [docs/ops/github-workflow.md](docs/ops/github-workflow.md) — the board, issues, PRs
- Review [docs/vision/](docs/vision/) to understand product direction
- Architecture map: [docs/architecture/](docs/architecture/) — bounded contexts and the ADRs
- Design system: [design/](design/) — Pencil files, ui-kit, and the exported artboards
- Product history: [ADR-0010](docs/architecture/adr/0010-pivot-to-self-hosted-single-user-tracker.md) — why Stockerly pivoted to a single-user tracker
