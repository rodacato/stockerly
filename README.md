<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="public/brand/wordmark-dark.png">
    <img src="public/brand/wordmark-light.png" alt="Stockerly" width="230">
  </picture>
</p>

[![CI](https://github.com/rodacato/stockerly/actions/workflows/ci.yml/badge.svg)](https://github.com/rodacato/stockerly/actions/workflows/ci.yml)

[![Ruby](https://img.shields.io/badge/Ruby-4.0.10-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Tailwind CSS](https://img.shields.io/badge/Tailwind_CSS-4-06B6D4?logo=tailwindcss&logoColor=white)](https://tailwindcss.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**Think before you buy or sell.** Stockerly helps one person understand how they invest and think
their next move through. It knows your purchases, shows you your patterns and questions you before you
get in or out. The decision is always yours.

It covers stocks, crypto and savings in Mexican pesos (CETES), each purchase at the exchange rate of
its own day. It is **self-hosted and single-user**: one instance, one account, no tiers. The interface
is in Mexican Spanish; the code, routes and docs are in English.

[Project page](https://rodacato.github.io/stockerly/en.html) ·
[Run it](#getting-started) ·
[Why it works this way](docs/vision/README.md)

![One decision in four screens: thinking a purchase through, writing the price at which you would leave, a day with nothing to do, and the notice that the price was reached](design/screens/story.webp)

> Captures of the running app with invented companies and figures; more on the
> [project page](https://rodacato.github.io/stockerly/en.html). Take them again with
> `bundle exec rspec script/site/screens.rb`.

## What it does

- **You decide, and it stays written.** You write why you hold something and the price at which you
  would leave. It is an intention, not an order.
- **It tells you when it is time.** A price you wrote that is reached goes first on *Hoy*, and to your
  email or phone if you turn those notices on. Everything else waits for a summary. When nothing is
  waiting it says so: *"Hoy no tienes que hacer nada"*.
- **It asks before you buy.** Your debts, your savings and your time frame, once; and for each purchase,
  how much it would weigh and what you would lose in a repeat of its worst fall of the year.
- **It says how you have done.** In dollars and in pesos, against the same money in the S&P 500 and in
  CETES. The exchange rate is the one of each purchase
  ([ADR-009](docs/architecture/adr/0009-fx-history-strategy.md)).
- **What can go wrong.** The risks a US company admits in its own SEC filings, with the original quote.
  It needs three things set: the contact email the SEC asks for, an AI model that you connect, and leave to
  read what you hold, because asking about a filing tells the provider which companies you own. Crypto has a
  fixed list with its sources.
- **Savings in pesos.** What your cetesdirecto statement says: where the money is, when it matures and
  whether it beats inflation.
- **Your purchases, without typing them.** The monthly PDF from Bitso or cetesdirecto, or a CSV. Of a PDF it keeps only the movements and holdings, never the file, your name or your
  account numbers.
- **Platícalo.** An optional assistant that answers from your own data. It sees your positions and what you
  wrote about your decisions only if you allow it ([ADR-031](docs/architecture/adr/0031-the-assistant-is-an-invoked-surface.md)).
- **Color measures a fall, never a recommendation.** It says how far something is below its own high, with
  the number beside it.

Also inside: price, RSI and calendar alerts, saved links from the browser, two-factor with recovery codes
([ADR-018](docs/architecture/adr/0018-totp-with-recovery-codes.md)), an error tracker that runs in the
instance ([ADR-020](docs/architecture/adr/0020-internal-error-tracker.md)) and an installable PWA that
never caches your figures.

## Architecture

Pragmatic DDD + Hexagonal Architecture with 8 Bounded Contexts:

| Context | Responsibility |
|---------|---------------|
| **Identity** | Single-user auth, two-factor, profile, onboarding |
| **Trading** | Decisions, exit prices, purchases, savings, imports, watchlist |
| **Alerts** | Rule management, evaluation, triggering |
| **Market Data** | External data: prices, fundamentals, earnings, FX, company filings |
| **Administration** | Integrations, sync logs, error tracker, instance settings |
| **Notifications** | Notification creation and delivery |
| **Assistant** | Platícalo and the reading of company filings; optional |
| **Usage** | A record of use that never leaves the instance; off by default |

Writes cross contexts through domain events only; reads follow the customer/supplier pattern in
[ADR-002](docs/architecture/adr/0002-trading-marketdata-boundary.md). See [CLAUDE.md](CLAUDE.md)
for the full architecture reference.

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Backend | Ruby 4.0.10, Rails 8.1 |
| Database | PostgreSQL 16 (multi-database: primary + Solid Cache + Solid Queue + Solid Cable) |
| Frontend | Hotwire (Turbo + Stimulus), Tailwind CSS 4 |
| Background Jobs | Solid Queue |
| Auth | `has_secure_password` (bcrypt, no Devise) + TOTP with recovery codes |
| Validation | dry-validation, dry-monads, dry-types, dry-struct |
| Copy | Rails I18n, single locale `es-MX`, managed with `i18n-tasks` |
| Deployment | Kamal 2, Docker, Cloudflare Tunnel |
| CI | GitHub Actions (RSpec, RuboCop, Brakeman, Bundler Audit, i18n-tasks) |

## What leaves your server

Nothing reaches the author: there is no telemetry. Data providers receive the symbols you hold and follow,
and the SEC, if you set a contact email, that email and which US companies you hold. An AI model, only if you connect one, receives your questions and the
data to answer them; what you hold and what you wrote, only if you allow it. Email and push notices pass
through the services you configure, and TradingView gets a symbol only if you agree to open its chart.

## Getting Started

The fastest path is the Dev Container (`Reopen in Container` → `bin/dev`). On bare metal
(Ruby 4.0.10 + PostgreSQL 16), `bin/setup` does the whole thing — gems, databases, server —
and seeds demo data when it creates the database. Then open **`http://localhost:4100`**. The
seeded demo login is `demo@stockerly.com` / `password123` (a regular user, not an admin). An
instance with **no** users opens the Setup Wizard instead, which creates the single account;
because the dev seeds always create users, reaching the wizard takes an empty database. No
Node.js needed.

**See [GETTING_STARTED.md](GETTING_STARTED.md) for the full guide** (both run paths, the
four-database setup, background jobs via `bin/jobs`, first-run check, and troubleshooting).

## Configuration

### API Keys

Stockerly ships a gateway per market-data provider in
[`app/contexts/market_data/gateways/`](app/contexts/market_data/gateways/), next to their shared base class, retry policy and HTTP plumbing. API keys are entered
during the Setup Wizard or later under Integrations, and stored encrypted on the provider's `Integration` record (not in Rails credentials). The registrations in
[`config/initializers/data_sources.rb`](config/initializers/data_sources.rb) are the source of truth:

| Provider | Data it serves |
|----------|----------------|
| [Alpaca](https://alpaca.markets/) | US stocks/ETFs/indices — history, news, dividends, splits |
| [Finnhub](https://finnhub.io/) | US prices, symbol search, news, earnings |
| [CoinGecko](https://www.coingecko.com/) | Crypto prices, history, market data |
| [DataBursatil](https://databursatil.com/) | BMV (Mexican market) prices, history, intraday |
| [Yahoo Finance](https://finance.yahoo.com/) | Prices, history, indices, dividends, splits, ticker search, fundamentals, financial statements (Python bridge, [ADR-017](docs/architecture/adr/0017-python-bridge-for-yahoo-finance.md)) |
| [Banxico](https://www.banxico.org.mx/SieAPIRest/) | Historical FX fixes and CETES rates |
| [ExchangeRate](https://www.exchangerate-api.com/) | Current FX rates |
| [Alternative.me](https://alternative.me/crypto/fear-and-greed-index/) | Crypto Fear & Greed sentiment |
| [SEC EDGAR](https://www.sec.gov/edgar) | Annual and quarterly filings of US companies. No key, but it asks for a contact email, set in Ajustes |

All providers are optional, and some need no key at all (Yahoo Finance, Alternative.me, SEC EDGAR). Yahoo Finance runs through a Python 3 bridge: outside Docker you need Python 3 and `lib/python/requirements.txt` installed (see [GETTING_STARTED.md](GETTING_STARTED.md)). With no keys configured the app still starts, but data comes only from the keyless sources: crypto prices need a free CoinGecko key. Rate limits are per-provider settings stored on
each `Integration` record, not hardcoded, so consult the provider's current terms rather than this
table.

## Running Tests

```bash
# Full suite
bundle exec rspec

# Single file
bundle exec rspec spec/contexts/trading/use_cases/execute_trade_spec.rb

# Single example
bundle exec rspec spec/contexts/trading/use_cases/execute_trade_spec.rb:15
```

## Code Quality

```bash
# Linting
bin/rubocop

# Security analysis
bin/brakeman

# Dependency vulnerabilities
bin/bundler-audit

# CI pipeline — the steps are listed in config/ci.rb
# Note: bin/ci has no test step — run `bundle exec rspec` separately.
bin/ci
```

Install local git hooks to reduce accidental secret leaks:

```bash
bin/setup-hooks
```

## Deployment

Stockerly deploys to any Linux server using **Kamal 2** with Docker.

The reference deployment uses Hetzner VPS + Cloudflare Tunnel (no inbound ports needed). That
tunnel is how *this* instance is exposed, not a dependency you inherit —
[ADR-019](docs/architecture/adr/0019-self-contained-by-default.md) keeps the app working without
any of the maintainer's infrastructure.

See [docs/ops/deploy.md](docs/ops/deploy.md) for the complete deployment guide, including
[running the read-only Kamal commands from the devcontainer](.devcontainer/README.md#deploy-tooling-from-the-container).

## Documentation

| Document | Description |
|----------|-------------|
| [GETTING_STARTED.md](GETTING_STARTED.md) | Run Stockerly locally — both paths, databases, jobs, troubleshooting |
| [docs/](docs/) | Documentation index (vision, architecture, ops) |
| [docs/vision/](docs/vision/) | Product north, audience, JTBDs, non-goals |
| [docs/architecture/](docs/architecture/) | Bounded contexts map + ADRs |
| [design/](design/) | Brand, captures of the app, and the Pencil files (which trail the current screens) |
| [docs/ops/github-workflow.md](docs/ops/github-workflow.md) | How work is tracked: the board, issues, PRs |
| [docs/ops/deploy.md](docs/ops/deploy.md) | Production deployment guide |
| [CHANGELOG.md](CHANGELOG.md) | Release history |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution model |
| [RELEASING.md](RELEASING.md) | Versioning and release process |
| [SECURITY.md](SECURITY.md) | Security policy and vulnerability reporting |
| [CLAUDE.md](CLAUDE.md) | Architecture reference (DDD, bounded contexts, conventions) |

## Contributing

Stockerly is built first as Adrian's daily-driver and packaged
so any technically capable person can stand it up. See
[docs/vision/audience.md](docs/vision/audience.md) for the audience model,
[docs/ops/github-workflow.md](docs/ops/github-workflow.md) for how work is tracked, and
[CONTRIBUTING.md](CONTRIBUTING.md) for how to contribute.

If you find a bug or have a question, open an [issue](https://github.com/rodacato/stockerly/issues).

## Disclaimer

Stockerly helps you think; it is not investment advice and never tells you to buy or sell. Prices, fundamentals and FX rates come
from third-party providers and can be late or wrong; check anything you act on against your broker.

You run your own instance and you answer for it. It is software you host, not a service anyone
provides to you, which is why it ships no privacy notice or terms of service
([ADR-026](docs/architecture/adr/0026-no-legal-pages-on-a-self-hosted-instance.md)). If you open
your instance to other people, the data-protection obligations that brings are yours.

## License

[MIT](LICENSE) — 100% free and open source. Provided "as is", without warranty of any kind.
