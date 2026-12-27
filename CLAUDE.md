# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Stockerly is a **self-hosted, single-user** companion for investment decisions — stocks (USD), crypto, and Mexican fixed income (CETES), with correct MXN/USD figures. The unit is a decision, not a metric ([ADR-033](docs/architecture/adr/0033-the-unit-is-a-decision.md)). Built with Rails 8.1 (exact version in `Gemfile.lock`), PostgreSQL 16, Hotwire, and Tailwind CSS 4. It uses a pragmatic DDD + Hexagonal Architecture with 8 Bounded Contexts: Identity, Trading (includes Watchlist), Alerts, Market Data, Administration, Notifications, Assistant, Usage.

The multi-user closed beta was run and failed on UX grounds; the audience was dropped and the multi-user surface deleted in place — see [ADR-0010](docs/architecture/adr/0010-pivot-to-self-hosted-single-user-tracker.md). There is one account, created by the first-boot Setup Wizard. "Self-hosted for anyone" is packaging discipline, not a mandate to build for hypothetical users.

100% open source — no pricing tiers, no premium features.

## AI Assistant Identity

Read `IDENTITY.md` at the project root — it defines the AI assistant's role as **Staff Software Engineer & Product Architect** specialized in Rails, DDD, and fintech. Follow its working principles, technical expertise, and communication style.

## Commands

```bash
# Development server (Rails + Tailwind CSS watch)
bin/dev

# Run all tests
bundle exec rspec

# Run all tests, one process per CPU, each with its own databases (what CI runs; no coverage)
bin/rspec-parallel

# Run single file or line
bundle exec rspec spec/contexts/alerts/use_cases/create_rule_spec.rb
bundle exec rspec spec/contexts/alerts/use_cases/create_rule_spec.rb:15

# Linting
bin/rubocop
bin/rubocop -A          # auto-correct

# Security
bin/brakeman            # static analysis
bin/bundler-audit       # gem vulnerabilities

# Local code quality (complexity / smells / duplication) — preventive, pre-Sonar
bin/quality             # RubyCritic on Ruby files changed vs origin/master
bin/quality app lib     # whole-repo baseline (noise tuned in .reek.yml)

# ADR conventions a grep can see — runs in CI, no Rails boot
bin/checks              # boundaries, use-cases, design-tokens, number-format, icons
bin/checks boundaries   # one, by id
# A false positive is answered with `stockerly:allow(<check>) <reason>` on the
# offending line, or a row in script/checks/baseline.yml — never by removing
# the check. Baseline counts are a ratchet: exceeding one fails, and a row the
# code has fallen below is reported as stale so it can be trimmed.

# Local CI pipeline (setup + rubocop + checks + bundler-audit + importmap audit + brakeman)
# config/ci.rb declares NO rspec step — run the suite separately.
bin/ci

# Database — names derive from the checkout directory, so each git worktree has its own.
# A worktree's carry the main checkout too (stockerly__<worktree>), which is what lets
# db:worktrees see them once the worktree is gone.
bin/rails db:migrate
bin/rails db:seed
bin/rails db:reset      # drop + create + migrate + seed
bin/rails db:worktrees        # every database group on this server + the worktree it belongs to
bin/rails db:worktrees:prune  # drop the groups whose worktree is gone (FORCE=1 skips the prompt)

# Background jobs
bin/jobs                # starts Solid Queue worker

# Clear bootsnap cache (fixes stale config issues)
rm -rf tmp/cache
```

### Before opening a PR

Run `bin/quality` on the changed files and act on the result. Decision rule:

- A new or modified file rated **D or F** → fix the flagged smells, or justify in one line why it stays.
- Real Reek smells (FeatureEnvy, NestedIterators, DuplicateMethodCall) → fix. Idiom noise is already tuned out in `.reek.yml`.
- It's advisory, not a hard gate — SonarQube in CI (`ci-quality.yml`) is the enforcing gate. Don't wire `bin/quality` into `bin/ci`.

## Architecture

### Hexagonal Architecture + DDD + Event-Driven

Code is organized by **bounded context**, not by technical layer. Each context owns its contracts, domain services, events, handlers, and use cases together.

```
Controller → UseCase.call(params) → Contract (validate) → Domain Logic → EventBus.publish(event)
     ↑                                                                           ↓
Turbo Stream / HTML response                                           Handlers (sync/async)
```

### Bounded Contexts (`app/contexts/`)

| Context | Namespace | Intent |
|---------|-----------|--------|
| **Identity** | `Identity::` | Single-user lifecycle: auth, profile, onboarding |
| **Trading** | `Trading::` | Trade execution, portfolio management, watchlists, dashboard, trends |
| **Alerts** | `Alerts::` | Alert rule management, evaluation, triggering |
| **Market Data** | `MarketData::` | External data: prices, fundamentals, news, earnings, indices, gateways |
| **Administration** | `Administration::` | Instance ops: integrations, sync logs, instance settings (asset CRUD moved to `/tracked` per D9) |
| **Notifications** | `Notifications::` | Notification creation and delivery |

Each context has this structure:
```
app/contexts/{context_name}/
├── contracts/     # Dry::Validation input validation
├── domain/        # Pure business logic (calculators, evaluators, presenters)
├── events/        # Dry::Struct immutable domain events
├── gateways/      # Faraday HTTP adapters (Market Data only)
├── handlers/      # Event reaction logic (static .call, optional async?)
├── queries/       # Public read API for other contexts (not every context has one)
└── use_cases/     # Dry::Monads orchestration (Success/Failure)
```

### Shared Infrastructure (`app/shared/`)

Cross-cutting code with **no namespace change** — available everywhere:

| Path | Contents |
|------|----------|
| `app/shared/base/` | `ApplicationUseCase`, `ApplicationContract` |
| `app/shared/domain/` | Cross-context domain services (`ApiKeyResolver`, `CircuitBreaker`, `GatewayChain`, `GainLoss`, `PythonRunner`, …) — list the directory for the rest |
| `app/shared/events/` | `BaseEvent`, `EventBus` |
| `app/shared/types/` | `Types` (Dry::Types definitions) |

`ApiKeyResolver` replaced `KeyRotation`: [ADR-015](docs/architecture/adr/0015-one-api-key-per-provider.md) retired multi-key pools, so there is one key per provider. `ActivityRecorder` was deleted with the `user_activity` telemetry in the 2.0 cleanup.

### Market Data Gateways

`app/contexts/market_data/gateways/` holds the concrete provider gateways — Alpaca, Finnhub, CoinGecko, DataBursatil, Yahoo Finance, Banxico, ExchangeRate (`FxRatesGateway`), and Alternative.me (`CryptoFearGreedGateway`). Beside them sit the base class (`MarketDataGateway`), `ApiKeyNotConfiguredError`, `RetryPolicy`, the `ResolvesApiKey` module the keyed gateways share, and `PerformsRequests` — the Faraday plumbing (connection assembly, `get_json`, and the `failure_from` / `transport_failure` hooks) that the HTTP gateways include. Yahoo Finance is the only fundamentals source: company overview and financial statements (ADR-017's 2026-09-16 amendment). Registration and fallback priority live in `config/initializers/data_sources.rb`. **Polygon.io, CNN, Alpha Vantage and FMP are retired** (`db/migrate/20260826210000_remove_retired_integrations.rb`, `20260916130000_remove_alpha_vantage_integration.rb`, `20260916140000_remove_fmp_integration.rb`) — do not cite them as sources.

### Autoloading (Zeitwerk)

Configured in `config/application.rb`. Context subdirectories map to explicit Ruby modules:

- `app/contexts/alerts/domain/alert_evaluator.rb` → `Alerts::Domain::AlertEvaluator`
- `app/contexts/market_data/gateways/banxico_gateway.rb` → `MarketData::Gateways::BanxicoGateway`
- `app/contexts/identity/events/first_admin_created.rb` → `Identity::Events::FirstAdminCreated`

Shared infrastructure uses Zeitwerk collapse — no namespace prefix:
- `app/shared/domain/circuit_breaker.rb` → `CircuitBreaker` (no prefix)

### Cross-Context Communication

**Writes** that cross context boundaries flow exclusively through domain events. **Reads** follow the customer/supplier pattern documented in [ADR-002](docs/architecture/adr/0002-trading-marketdata-boundary.md): a downstream context may call the supplier's public read API (use cases and `Queries::*` objects, plus domain services explicitly marked as read API), but never reaches into the supplier's ActiveRecord models or gateways.

Declared customer/supplier pairs, each one-directional: **Trading → MarketData** (ADR-002), **Alerts → MarketData** (ADR-002's 2026-09-04 amendment), and **Alerts → Trading** ([ADR-025](docs/architecture/adr/0025-alerts-reads-trading.md)), whose read crosses as plain data — `Trading::Queries::OpenHoldings` returns hashes, not `Position` records — and **Assistant → Trading** (ADR-031's 2026-10-22 amendment), the same way, behind the owner's switch. Further pairs adopt the pattern via additional ADRs.

Where two contexts write the same table, [ADR-024](docs/architecture/adr/0024-asset-ownership-by-column.md) settles it **by column**: Administration owns `Asset`'s identity and lifecycle (`symbol`, `name`, `asset_type`, `currency`, `country`, `exchange`, `sector`, `logo_url`, `sync_status`, `provider_symbols`, `former_symbols`) and publishes `Administration::Events::AssetCreated` / `AssetDeleted`; MarketData and the sync jobs own the observed data (`current_price`, `volume`, `market_cap`, `data_source`, `last_synced_at`, `yield_rate`, …) and publish `AssetPriceUpdated` / `AssetFundamentalsUpdated`. A context needing a write across that seam calls the owner's use case (`Administration::UseCases::Assets::EnsureListed`). Reads of `Asset` stay shared. `SystemLog` and `AuditLog` are infrastructure, not shared kernel — any context may write them.

```ruby
# Writes: events (unchanged)
EventBus.subscribe(MarketData::Events::AssetPriceUpdated, Alerts::Handlers::EvaluateAlertsOnPriceUpdate)

# Reads: supplier's public API
sentiment    = MarketData::Queries::CurrentFearGreed.call
observations = MarketData::Queries::NotableObservations.call(asset_ids: ids)
```

Forbidden in Trading: direct AR model access (`MarketIndex.major`, `FearGreedReading.latest_*`, `TechnicalObservation`) and direct gateway instantiation (`MarketData::Gateways::*.new`).

Key cross-context flows:
- `MarketData::Events::AssetPriceUpdated` → `Alerts::Handlers::EvaluateAlertsOnPriceUpdate` (write event)
- `Trading::Events::SplitDetected` → `Trading::Handlers::AdjustPositionsOnSplit` (write event)
- `Identity::Events::FirstAdminCreated` → `Identity::Handlers::CreatePortfolioOnRegistration` (write event) — public registration is gone; the single account is created by the Setup Wizard
- `Administration::Events::AssetCreated` → `MarketData::Handlers::SyncAssetOnCreation` (write event, ADR-024)
- `MarketData::Queries::*` consumed by Trading and Alerts, `Notifications::Queries::AlreadySent` consumed by Trading and MarketData (read API per ADR-002)

### Use Case Base Classes

Two base classes per [ADR-006](docs/architecture/adr/0006-simple-use-case-criterion.md). Choose by what the use case actually needs.

**`ApplicationUseCase`** — for use cases that compose, validate, or publish:
- `Dry::Monads[:result, :do]` — `yield` for monadic composition
- `validate(ContractClass, params)` — returns `Success(attrs)` or `Failure([:validation, errors])`
- `publish(event)` — dispatches via `EventBus`, returns `Success(event)`
- Returns `Success(value)` / `Failure(tuple)`. Callers pattern-match.

**`SimpleUseCase`** — for trivial wrappers without ceremony:
- Only provides `.call` class-method delegation. No monads, no validate, no publish.
- Use for pure reads (returns the value directly), single-resource mutations with a canonical 404 (use `find!`; let `ActiveRecord::RecordNotFound` propagate), and predicates (returns true/false).
- Returns raw value. Callers consume it directly; controllers `rescue ActiveRecord::RecordNotFound` / `rescue ActiveRecord::RecordInvalid` for the failure paths.

Decision rule — four tests, all of them: if the use case needs `yield`, `validate`, base-class `publish`, **or has a caller that pattern-matches its result**, it stays on `ApplicationUseCase`. Otherwise → `SimpleUseCase`. An inline `EventBus.publish(...)` is not `publish`. The invariant behind the rule: **a use case that never returns a `Failure` must not return a `Result`.** See `docs/architecture/conventions.md` for examples and [ADR-006](docs/architecture/adr/0006-simple-use-case-criterion.md) for the reasoning.

### EventBus

- Singleton at `app/shared/events/event_bus.rb` with `subscribe(event_class, handler)` / `publish(event)`
- Subscriptions wired at boot in `config/initializers/event_subscriptions.rb`
- Handlers with `self.async? = true` are enqueued via `ProcessEventJob` (Solid Queue)
- **Tests must call `EventBus.clear!` before each spec** (configured in `rails_helper.rb`)

### Controllers

- `AuthenticatedController` — base for logged-in pages (session timeout, authentication, onboarding redirect). The navbar's unread count is a helper, not a `before_action`, so a request that renders no navbar does not pay for it
- `Admin::BaseController` — inherits from `AuthenticatedController`, adds `require_admin` guard
- Controllers delegate to Use Cases and pattern-match on results:
  ```ruby
  case UseCase.call(params:)
  in Dry::Monads::Success(value) then ...
  in Dry::Monads::Failure[:validation, errors] then ...
  end
  ```

### Models

No `repositories/` layer — ActiveRecord is used directly as the driven adapter.

### Frontend Stack

- **CSS:** Tailwind CSS 4 with a custom theme. The code is the source of truth for the look; the Pencil files in `design/` trail it. Captures for the README and Pages: `design/screens/`, from `script/site/screens.rb`.
- **Icons:** Material Symbols Outlined, inlined as SVG (ADR-028)
- **Typography:** Archivo, served by the app (`app/assets/fonts/`); the system monospace where digits align
- **Charts:** `lightweight-charts` for time series, inline CSS/SVG for the rest

### Layouts

Layouts live in `app/views/layouts/` (`application` is the base; the mailer layouts are there too). There is **no** `admin` layout — the admin screens render under `app`.

### Access Zones

- **Public:** `/` (302 → `/login`), `/login`. There are no legal pages ([ADR-026](docs/architecture/adr/0026-no-legal-pages-on-a-self-hosted-instance.md)): the MIT license carries the terms
- **First boot:** `/setup` — `ApplicationController#redirect_to_setup` sends every request here while no user exists; `SetupController#require_no_users` redirects away once one does. Then `/onboarding` (one purchase or a statement) → `/onboarding/notices` → `/onboarding/security` → `/dashboard`; no step asks for an API key.
- **Authenticated:** `/dashboard`, `/holdings` (Compras), `/decisions`, `/savings` (Ahorro en pesos), `/alerts`, `/tracked` (from Ajustes), `/trades/import`, `/market/:symbol`, `/search`, `/notifications`, `/settings`, `/help`
- **Password Reset:** `/forgot-password`, `/reset-password/:token`
- **Second factor (ADR-018):** `/two-factor` and `/recovery-code` are reachable only with a pending login; `/two-factor/setup` and `/two-factor/codes` are enrolment, behind a full session
- **Admin:** `/admin/integrations`, `/admin/logs`, `/admin/errors` (ADR-020, gated by the `developer_mode` switch), `/admin/settings`, `/admin/jobs` (Mission Control)

The standalone `/market` listing, `/news` and `/earnings` were deleted in the 2.0 cleanup (D31), and Panorama, Señales, Descubrir, Tu plan, Consolidado, Activos and Historial with [ADR-033](docs/architecture/adr/0033-the-unit-is-a-decision.md)'s last phase; their old addresses redirect (`config/routes.rb`). Earnings now show as the next report date on the asset page's *Lo tuyo* card (`market/_mine`) and in *Lo que viene* on Hoy for assets you hold. There is no earnings-history view. `/admin/assets` is gone (D9): the catalogue is managed from `/tracked`.

## Test Structure

```
spec/
├── contexts/         # Mirrors app/contexts/ — one folder per bounded context, same subfolders as the code
├── shared/           # Mirrors app/shared/ — base classes, domain, events
├── models/           # Validations, enums, associations, scopes
├── requests/         # HTTP smoke tests, guards, CRUD flows
├── controllers/ views/ helpers/ mailers/ jobs/ tasks/   # One folder per Rails layer
├── system/           # Capybara end-to-end browser tests
├── integration/      # Multi-layer flow tests
├── lib/              # lib/ code — Stockerly::Checkout, WorktreeDatabases
└── factories/        # FactoryBot definitions
```

**Measure the suite; do not quote it.** The example count and the coverage figures move with every merge, so a number copied out of this file into a PR, an issue or a report is stale the moment it is written. `bundle exec rspec` prints the count and regenerates `coverage/` (SimpleCov, branch coverage enabled), writing the percentages to `coverage/.last_run.json` and the report Sonar reads to `coverage/coverage.json`; `--dry-run` gives the count alone. Every run also prints the commit, branch and dirty flag it ran against, on the line under the seed — cite that, not this paragraph.

The example count is deterministic across seeds; coverage is not, because which examples exercise a branch depends on the order they run in. Read `coverage/.last_run.json` from your own run rather than a figure someone wrote down.

## Environment Gotchas

- **`rails_helper.rb` forces `ENV['RAILS_ENV'] = 'test'`** (not `||=`) — a shell that exports `RAILS_ENV=development` would otherwise run the suite against the development database
- **Rails 8.1 host authorization** blocks unknown hosts (403) — disabled in `test.rb` with `config.hosts.clear`
- **`allow_browser versions: :modern`** returns 406 (not 403), only fires when User-Agent contains a recognized version string
- **`:unprocessable_content`** replaces deprecated `:unprocessable_entity` in Rails 8.1
- **Ruby pattern matching:** `case/in Dry::Monads::Success(value)` / `Failure[:tag, payload]` works (dry-monads implements `deconstruct`/`deconstruct_keys`) and is the canonical controller style — used across the controllers (see the Controllers example above). Use `if result.success?` only for a plain boolean check where you don't need to destructure the value.
- **Solid Cable** is used in development (not async adapter) for cross-process Turbo Stream broadcasts

## Conventions

### Language (3 zones, Rails I18n adopted)

| Zone | Language |
|---|---|
| Chat with Adrian | Español |
| Repo artifacts (commits, issues, PRs, code, comments, docs in `docs/`) | English |
| User-facing UI (views, flashes, mailers, page titles, controller error strings) | **es-MX** |

**Rails I18n, single locale (`es-MX`), managed with `i18n-tasks`.** User-facing copy lives in `config/locales/es-MX.yml` behind lazy lookups (`t(".key")`); code artifacts stay English **including routes** (`/dashboard`, `/assets`, `/alerts`, `/settings`). Adopted **surface by surface as the 2.0 redesign is translated** — a screen gets its keys when its slice lands, so hardcoded es-MX in a not-yet-redesigned view is expected, not a defect. See [ADR-0011](docs/architecture/adr/0011-adopt-i18n-for-the-2.0-redesign.md), which supersedes ADR-0007: deferring was right while the alternative was rewriting working screens, and stopped being right once every string was being rewritten anyway.

### Other

- Pragmatic over dogmatic — DDD is a tool, not religion
- No over-engineering: only implement what was requested
- Frontend-first: static views first, then connect backend
- Auth via `has_secure_password` (no Devise), `generates_token_for :password_reset` for reset tokens
- Money is modeled as a plain `decimal` amount + ISO `currency` string — no Value Object layer
- No `ransack` — use ActiveRecord scopes with ILIKE for search/filters

### Commit Style

Follow `CONTRIBUTING.md` conventions:
- [Conventional Commits](https://www.conventionalcommits.org/) — `type(scope): description`, and
  `type!:` for a breaking change. `script/release_changelog.rb` reads the prefix to write the
  release's changelog entry, so a subject without one has to be pasted in by hand
- Imperative mood ("Add feature" not "Added feature")
- First line under 70 characters, prefix included
- One commit per logical step
- Never commit API keys, `*.key` files, or `.env` with real values

Releases are cut by `.github/workflows/release.yml` from a dispatch — bump, generated changelog
entry, a `release/vX.Y.Z` branch you open the PR for, then tag and GitHub Release on merge. See
`RELEASING.md`.

## Documentation

| Doc | Path |
|-----|------|
| Vision (norte + audience + JTBDs + non-goals) | `docs/vision/` |
| Architecture map + ADRs | `docs/architecture/` |
| Expert Panel (core, situational, and the user's seat) | `docs/vision/experts.md` |
| **How work is tracked (board, issues, research)** | `docs/ops/github-workflow.md` |
| Deployment Guide | `docs/ops/deploy.md` |
| Brand, captures of the app, Pencil files (they trail the code) | `design/` |
| AI Identity & Principles | `IDENTITY.md` |
| Contributing Guide | `CONTRIBUTING.md` |
