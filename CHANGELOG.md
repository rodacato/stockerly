# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Entries are generated, not written by hand: `script/release_changelog.rb` builds each version's
entry from the [Conventional Commits](https://www.conventionalcommits.org/) since the previous tag
(how a release is cut: [RELEASING.md](RELEASING.md), which commit prefix lands where:
[CONTRIBUTING.md](CONTRIBUTING.md)). The one thing written by hand is operator-facing prose under
the Unreleased heading below: upgrade notes for a migration that changes data, a new variable or secret, or a
behaviour that changed. The next release moves it to the top of its entry, so between releases this
section is empty or holds only that prose.

## [Unreleased]

## [0.5.0] - 2026-12-26

### Upgrade notes

- **Production no longer boots without the three `ACTIVE_RECORD_ENCRYPTION_*` keys.** It used to fall
  back to placeholder keys that are public in this repository. An instance that already sets them needs
  nothing. An instance that never did has its provider API keys and two-factor secrets encrypted with
  the placeholders, and new keys cannot read them:
  1. Generate values with `SECRET_KEY_BASE_DUMMY=1 bin/rails db:encryption:init` and set them.
  2. Clear the old data with `bin/rails runner 'User.update_all(otp_secret: nil, otp_enrolled_at: nil); Integration.update_all(api_key_encrypted: nil)'`.
  3. Enter the provider API keys and set up two-factor again.
- **The app opens on a different screen.** *Hoy* now says whether something waits for an answer, and the
  menu is *Hoy · Compras · Decisiones · Platícalo*. The previous dashboard is at `/panorama`, and the
  portfolio's history at `/portfolio`, linked from *Compras*.
- **Fourteen migrations.** They run on deploy. Thirteen only add tables and columns. One changes data:
  `20261226230000` turns off the assistant's permission to read your holdings, because that permission now
  also covers what you wrote about your decisions. Turn it on again in *Ajustes · Asistente* if you want it.
- **One summary instead of two notices.** The 18:30 digest is gone. A summary goes out at 8:00, Mexico City,
  and on Sundays it covers the week. Exit prices that are reached are still sent at once.
- **To read company filings,** set a contact email for the SEC in *Ajustes · Estado y mantenimiento*. Risks also
  need a connected model and the permission above. Without them the section says what is missing.
- **Reading PDF statements needs the Python packages** in `lib/python/requirements.txt`. The production image
  installs them; anywhere else, install them again.
- **Logs changed shape.** Each event is one JSON line from semantic logger, not Lograge. Update any filter or
  alert that reads them.

### Added

- **decisions:** save a link and a quote from the browser to an asset
- **notices:** send one summary a day, and the week's on Sunday
- **assistant:** say what can go wrong with each company, from its own reports
- **assistant:** let Platícalo read what the owner wrote
- **import:** point out what a statement does not match
- **savings:** say what matures, what gets charged and whether it beats inflation
- **savings:** read a cetesdirecto statement
- **import:** read Bitso's monthly statement in the app
- **decisions:** show how each decision turned out
- **portfolio:** set Compras beside the same pesos in the S&P 500 and CETES
- **portfolio:** open Compras on how the purchases have done
- **portfolio:** compare the portfolio with the same money in SPY
- **settings:** download the trades and everything the owner wrote
- **trading:** think a purchase through before the broker
- **trading:** list what is watched and what was decided
- **trading:** answer a crossed exit price
- **trading:** decide on a holding from its page
- **ui:** open on Hoy, which says whether something waits
- **trading:** keep a crossed exit price pending and notify once
- **ui:** serve the text font from the app
- **trading:** keep a reason and exit prices for each holding
- **ui:** wear the new palette and a four-item menu
- **ops:** add http_request_duration_seconds histogram
- **ops:** log every event as one JSON line with semantic logger

### Fixed

- **decisions:** say in Spanish that a text is too long
- **brand:** give the installed icon a light plate
- **market-data:** read a report that carries a bad byte
- **assistant:** answer the third review of phase 4
- **assistant:** answer the second review of phase 4
- **assistant:** answer what the reviews of phase 4 found
- **decisions:** spare a later purchase's exit even after it was moved
- **import:** leave a rebuy open beside its unsettled sale
- **import:** close a sale on its own only when nothing is in doubt
- **savings:** end or keep an exit by when the shares were bought
- **savings:** match every charge to its own purchase, and spare later exits
- **savings:** settle sales across files and charges across months
- **savings:** keep the promises the screens make
- **import:** recognise a repeated trade in very low-priced assets
- **import:** tell a repeated trade by its printed amount
- **trades:** refuse to undo a sale that was followed by a new purchase
- **import:** bound what a hostile PDF can cost
- **trades:** keep one holding per asset and every fixable trade in sight
- **import:** recognise a saved trade whichever file came first
- **portfolio:** apply what the phase 2 testers found
- **trades:** count the days to correct a trade from when it was saved
- **trading:** apply a file's splits to everything but open holdings
- **trading:** settle the edges of closed holdings and split restores
- **decisions:** give exits back with a corrected sale and carry splits in the CSV
- **decisions:** keep the promises across splits, restores and closed holdings
- **decisions:** act on the first-use and design reviews
- **ops:** keep the queue out of the web process when SOLID_QUEUE_IN_PUMA is false
- **security:** refuse to boot production without encryption keys
- **deps:** bump curl_cffi to 0.17.0 (CVE-2026-111497)
- **assistant:** keep a question still being answered in a follow-up
- **assistant:** keep a saved answer when only its last broadcast fails
- **trading:** count a trade dated today that a rebuilt snapshot left out
- **assistant:** fail an answer the token limit cut off
- **assistant:** leave unanswered questions out of a follow-up's context
- **assistant:** fail a broken answer cleanly instead of leaving it streaming
- **assistant:** fail a queued question once the provider is disconnected
- **market-data:** stop labelling a US stock's Yahoo dividend as MXN
- **trading:** stop day gain subtracting a rebuilt backdated trade twice
- **alerts:** stop an asset's first price firing a crossing rule
- **ops:** restore CGI.parse so clustered /metrics renders

### Documentation

- **ops:** make the backup and restore steps hold
- **changelog:** write the upgrade notes of the next release
- **site:** answer the reviews of the page
- describe the decision screens in the README and the docs
- **site:** follow one decision on GitHub Pages
- **adr:** propose how a provider's statement comes in
- **adr:** accept ADR-033
- make the decision the unit of the product
- plan on the private board instead of a GitHub Project
- add the maintenance lane to the delivery workflow

### Maintenance

- **brand:** draw the icon, cards and error pages in the current look
- **deps:** bump actions/upload-pages-artifact from 5.0.0 to 5.0.1
- **deps:** bump sonarsource/sonarqube-scan-action from 8.5.1 to 9.0.0
- **deps:** bump yfinance from 1.8.0 to 1.9.0 in /lib/python
- **deps:** bump rails_semantic_logger from 5.4.0 to 6.0.0
- **deps:** bump the minor-and-patch group with 3 updates
- **deps:** bump five gems past their published advisories
- **deps:** bump kamal from 2.12.0 to 2.13.0
- **deps:** bump the minor-and-patch group across 1 directory with 2 updates
- **deps:** update gems, curl-cffi and actions, with crass patched
- **deps:** bump pg
- **deps:** update gems, actions and Ruby to 4.0.10
- drop references to local tooling that no longer exists
- **deps:** bump yfinance from 1.7.0 to 1.8.0 in /lib/python
- **deps:** bump ghcr.io/devcontainers/features/node
- **deps:** bump soupsieve
- **deps:** bump the minor-and-patch group across 1 directory with 8 updates
- **deps:** bump gems with published advisories
- **deps:** bump actions/setup-python from 7.0.0 to 7.1.0
- **deps:** bump zizmorcore/zizmor-action from 0.7.1 to 0.8.0
- **deps:** group bundler minor and patch updates
- **devcontainer:** install trivy and osv-scanner with pinned checksums
- **deps:** watch lib/python with Dependabot

### CI

- **quality:** make semgrep and trivy block a merge
- **quality:** make gitleaks block on a leaked secret
- resolve Python requirements on 3.13, the image's interpreter

## [0.4.0] - 2026-10-24

### Upgrade notes

- **Ruby 4.0.9.** The image moves from 4.0.6, whose bundled `resolv` 0.7.0 is affected by
  CVE-2026-80212 and CVE-2026-80213; 4.0.9 ships 0.7.2. The deploy rebuilds the image, so there is
  nothing to do beyond deploying, but this is the reason not to skip the release.
- **Five migrations, all additive** (new tables for app opens, plans, assistant conversations and
  usage events; a column on alert preferences). They run on deploy and rewrite no existing data.
- **Nothing new to configure.** The morning push uses the VAPID keys web push already read; without
  them it stays off. Velita stays off until an Anthropic key is connected in *Ajustes · Asistente*,
  and usage recording stays off until its switch is turned on.

### Added

- **dashboard:** colour each sentiment reading by its zone (D175)
- **usage:** record the events the issues' metrics need, behind a switch
- **assistant:** give Velita her states, a search glance and five colours
- **assistant:** know the screen it was asked on, and read Señales
- **assistant:** explain concepts from knowledge, cite only the data
- **assistant:** read the owner's holdings when the switch is on
- **assistant:** ask again after a lost answer, and say once it is not advice
- **assistant:** read the drawer as a conversation
- **assistant:** read the market around a question
- **assistant:** let a planner choose what a question reads
- **assistant:** read through a registry of capabilities
- **market-data:** read fundamentals and observations as plain data
- **assistant:** open the drawer from Velita
- **assistant:** answer one question at /assistant
- **market-data:** read one asset as plain data for the assistant
- **settings:** connect the assistant in Ajustes · Asistente
- **assistant:** verify a connection with one Messages request
- **assistant:** carry the numbers gate and the Messages adapter from the probe
- **market:** explain each line of the financial statements
- **market:** explain each indicator on its Señales row
- **alerts:** show how far the price is from a rule's threshold
- **assets:** give the empty Holdings card a soft brand wash
- **settings:** put the account card on the brand surface
- **dashboard:** put Hoy's verdict on the brand surface
- **admin:** add the maintenance section to Estado y mantenimiento
- **admin:** run idempotent maintenance tasks as jobs
- **dashboard:** read an earnings season as one Hoy row per day
- **notifications:** push the morning summary of Hoy to the phone
- **market:** open the asset detail on what is the owner's
- **dashboard:** list the headlines published about what is tracked
- **dashboard:** add a US market volatility card from the VIX
- **dashboard:** put a central-bank decision on Hoy when it is near
- **trading:** read the allocation by sector as well as by type
- **trading:** compare the return with the IPC over the same dates
- **trading:** show how much of the patrimonio rides on the dollar
- **trading:** say on Hoy whether the owner is on their plan
- **dashboard:** explain every figure on Hoy with an inline ?
- **dashboard:** open the Panorama on a daily Hoy view
- **admin:** count daily opens of the cockpit
- **site:** restore the marketing landing in ES and EN on Soft Candle [#821]
- **design:** add the Soft Candle sheet and archive the disc [#821]
- **design:** mirror Soft Candle and verified figures in the flows [#821]
- **design:** finish kit 1.2.0 with the primary button [#821]
- **design:** bump the kit to 1.2.0 for Soft Candle [#821]
- **brand:** apply Soft Candle and clarify portfolio figures [#821]

### Fixed

- **dashboard:** show signals before the sentiment cards on a phone
- **assistant:** render the answer's Markdown instead of showing it
- **deps:** bump Ruby to 4.0.9
- **deps:** bump crass to 1.0.8 for GHSA-pq4g-8rxf-4g29
- **trading:** recapture a rate derived from the inverse pair
- **trading:** refuse an oversell at any point, not only in total
- **market-data:** keep a deep reverse split exact
- **admin:** export the log rows the list shows
- **admin:** read a page that is not a page number as the first one
- **assistant:** fail a reply that streamed no prose, so it can be retried
- **assistant:** read a null planner input as absent
- **market-data:** leave out a CoinGecko coin that came back unpriced
- **market-data:** read the next quarter by date, past the one reported
- **market-data:** keep a fractional split ratio from Yahoo
- **market-data:** read the newest Fear & Greed readings, oldest first
- **import:** refuse an oversell in the preview, and count only buys
- **trading:** read a split's rounding residue as zero shares
- **trading:** rebuild snapshots from a moved trade's earlier date
- **trading:** move a trade's rate with its date, unless typed by hand
- **trading:** read a blank date or fee in the edit row as unchanged
- **trading:** refuse a delete or edit a later sale depends on
- **trading:** refuse a trade whose asset currency has no rate yet
- **trading:** keep a running average cost across partial sales
- **onboarding:** seed an asset with the catalogue's currency and logo
- **errors:** say the detail is the latest occurrence, and read on a phone
- **usage:** read zero only where it was measured, counters on Uso
- **usage:** tell the truth about the switch, and lead with this week
- **search:** order catalogue results by their numbers, so CETES run 28 to 364
- **ui:** name CETES by their term instead of their symbol
- **assistant:** keep the IPC in the market card through its proxy
- **assistant:** find the planner's array without a backtracking regex
- **assistant:** suggest only what Hoy shows and keep Velita clear
- **assistant:** gate prose while it streams and harden the stream
- **assistant:** keep the API key with the host it was typed for
- **market:** show the share count as a count, not money
- **dashboard:** keep the VS CETES help button off its value
- **i18n:** pluralize the notices and job logs composed in Ruby
- **nav:** keep the Ajustes tab lit on Tu plan and Ayuda
- **identity:** link /help from the Ajustes hub
- **errors:** draw the candle mark and pass AA on error pages
- **ui:** show a refused save's toast above the open sheet
- **alerts:** group the thousands of a suggestion's holding
- **alerts:** state suggestion thresholds as inclusive, like >=
- **jobs:** stop asking for what an ETF or a CETE does not have
- **notifications:** keep each push on the phone and the badge intact
- **trading:** name a stock's sector from the overview, and an ETF as an ETF
- **market:** call a quote stale after 30 minutes, not 15
- **market:** read one earnings date per asset, the one the provider touched last
- **market:** open the detail of a symbol that carries a dot
- **dashboard:** let held assets decide Hoy's verdict, not a stale watch
- **site:** correct claims the code contradicts or does not back [#821]
- **design:** draw AssetRow as the single horizontal row the code renders [#821]
- **brand:** sanitize inline logo geometry [#821]
- **dashboard:** show a held and watched asset once in the radar
- **dashboard:** quote the unit price on every radar row
- **auth:** make auth inputs fill the card

### Changed

- delete eleven methods nothing calls
- **shared:** convert each PriceAnchor input once
- **shared:** move PriceAnchor to the shared domain
- **market:** delete the unlinked earnings-history tab
- **trading:** extract watchlist proximity and the CETES comparison

### Documentation

- **design:** mirror the errors fixes into its flow
- **design:** record D174 and mirror the measured weeks
- **design:** mirror the usage fixes into its flow
- **design:** split Errores and Uso into their own flows
- **adr:** record an opt-in usage record kept to the issues' metrics
- **design:** amend Velita's colours to D173 in her flow
- **adr:** let the assistant explain concepts, figures still gated
- **adr:** let the assistant read holdings behind a switch (ADR-031)
- **design:** mirror the assistant's conversation in its flow (D171, D172)
- **design:** record the conversation turn and its history (D171, D172)
- **design:** record the planner field and the searching state (D170)
- **design:** record what Velita ships in phase 1 (D169)
- **design:** record what Ajustes · Asistente ships first (D168)
- **vision:** add JTBD #8 — understand a term or a figure in place
- **adr:** accept ADR-031 and scope ADR-014 to what the app says alone
- **adr:** propose ADR-031, the assistant as an invoked surface
- **design:** list the newly drawn screens in the flow table
- **design:** list each flow's screens by band and record two Pencil traps
- **design:** draw how Hoy reads a plan and propose D157
- **design:** draw Tu plan in Ajustes and record D156
- **design:** move the brand panels to brand.pen, empty the playground
- **design:** draw Hoy in the cockpit flow and record D155
- **design:** move the Hoy view into the cockpit flow
- **design:** bring brand.pen and the playground to the Soft Candle logo
- **design:** draft the Hoy view in the playground
- **vision:** update the audience to the real moment of use
- **site:** state the scope in the hero and fix three claims [#821]
- **design:** re-export the canvases and update the index [#821]

### Maintenance

- **deps:** bump curl_cffi to 0.16.3
- **deps:** update every gem the constraints allow
- **deps:** bump zizmorcore/zizmor-action to 0.7.1
- **checks:** add assistant-isolation (ADR-031 §4)
- **brand:** keep brand sources in design/brand, build the kit on demand
- **deps:** bump pagy from 43.6.3 to 43.7.0
- **deps-dev:** bump simplecov from 1.3.0 to 1.3.2
- **deps:** bump rails_icons from 1.9.0 to 1.10.0
- **deps:** bump ghcr.io/devcontainers/features/node
- **deps:** bump thruster from 0.1.26 to 0.1.27
- **deps:** bump pg from 1.6.3 to 1.7.0
- **deps:** bump pagy from 43.6.2 to 43.6.3
- **deps:** bump lograge from 0.15.0 to 0.15.1
- **deps:** bump solid_cable from 4.0.2 to 4.1.0
- **deps:** bump sonarsource/sonarqube-scan-action from 8.2.2 to 8.3.0
- **deps:** bump rails from 8.1.3.1 to 8.1.4

### Testing

- cover the log export and two trade refusals
- insert price histories in bulk in the two slowest specs
- **market-data:** a report retires the estimate it replaced
- **market:** pin the query budget's clock, and count the usage read
- **assistant:** pin the clock for the market-context reads
- **market:** wait for the chart before reading its series

### CI

- add a 7-day cooldown to Dependabot updates
- lint workflows with actionlint and zizmor
- pin actions to SHAs and tighten workflow defaults
- name workflows by Category · Name and rename their files

## [0.3.0] - 2026-10-02

### Upgrade notes

- Migration `20260917120000` changes data and is irreversible: it marks the CoinGecko integration as
  needing an API key, so an instance that seeded it as keyless stops attempting keyless syncs.
- Saving an API key no longer marks the provider connected. It reads "Verificando" until the sync
  job probes the provider, so a Solid Queue worker (`bin/jobs`) has to be running for the status to
  settle.
- Changing the account email now asks for the current password, and updating the account or
  changing the password is limited to 5 attempts per minute.
- `config/locales/en.yml` is removed and production now inherits the fallback chain that
  `application.rb` declares (`es-MX`, `es`, `en`).

### Added

- **discover:** show the waves' age once past 6 hours
- **discover:** note SPY is the baseline on EWW · México
- **setup:** state that recovery needs outbound mail
- **settings:** require the current password to change the email
- **alerts:** explain each rule's indicator in a popover
- **assets:** show each holding's unrealised gain
- **assets:** show each holding's share of the portfolio
- **signals:** decode the arrow and colour with an info popover
- **dashboard:** name the patrimonio strip's destination
- **discover:** show the ranking window length
- **discover:** link wave rows to the asset page
- **alerts:** show when an active rule is next checked
- **alerts:** edit a rule in place from its card
- **auth:** state the second-factor window on the code screen
- **auth:** add a reveal toggle to password fields
- **admin:** show last run under each manual sync button

### Fixed

- **portfolio:** make the tie chip legible and judge CETES as printed
- **portfolio:** read a comparison tie as level, not ahead
- **settings:** limit attempts on account updates
- **market-data:** mark the seeded CoinGecko row as keyed
- **i18n:** show provider types in Spanish on the setup wizard
- **i18n:** let production inherit the declared fallback chain
- **market-data:** record CoinGecko as needing an API key
- **admin:** verify an API key before reporting it connected
- **alerts:** flag rules whose symbol left the catalogue
- **alerts:** close the rule sheet after a successful save
- **sync:** stop pointing orphaned integrations at a missing UI
- **onboarding:** mark stored API keys as saved on step 1

### Changed

- **trading:** rebuild snapshots in one upsert

### Documentation

- **changelog:** explain how entries are made and carry the 0.3.0 upgrade notes
- **contributing:** say what feeds a release and what a PR must not touch
- **releasing:** say what to do before and after cutting a release
- move the assistant plan out of the repo root
- fix dead design references in code comments
- **design:** close D124 and D150, restore D111, drop dead anchors
- **design:** drop stale prose from the exports index
- **design:** order kit changelog ascending, note retired files
- **design:** refresh README kit versions and drop progress log
- **research:** add banners, fold and delete shipped notes
- **ops:** drop restated values and the card incident story
- **vision:** drop a contradiction non-goals never stated
- **vision:** correct claims the code has overtaken
- **architecture:** date ADR footnotes, drop dead links and private refs
- **architecture:** show amendments in ADR status lines
- **architecture:** fix stale claims in conventions and symbols
- **architecture:** correct the README against the code
- **site:** sync the interface row and soften the no-keys claim
- **github:** drop beta wording, private link and retired labels from templates
- **agents:** point to the panel doc, fix retired seat and stale terms
- **identity:** remove closed-beta and sprint-era text, fit 200 lines
- **releasing:** drop the roadmap-phase mapping table
- **setup:** document the Python prerequisite, point bin/ci at config
- **readme:** fix credentials claim, drop copied counts
- **security:** replace Rails credentials claims with real key handling
- **claude:** fix stale layouts, checks, tree; drop copied counts
- **checks:** name the public/ pages as the third token exclusion
- **site:** stop telling self-hosters to run master

### Maintenance

- **deps:** bump brakeman to 8.1.0

### Testing

- **system:** let the optimistic write land before reading it
- **system:** wait for the save before counting trades
- **settings:** cover the account form re-render on invalid input

### CI

- **deps:** give Dependabot commits a conventional prefix

## [0.2.0] - 2026-09-22

### Alpha Vantage and FMP retired (2026-09-16)

#### Changed
- Yahoo Finance is the only fundamentals source: the company overview joins the financial statements on the Python bridge ([ADR-017](docs/architecture/adr/0017-python-bridge-for-yahoo-finance.md), 2026-09-16 amendment). No API key is needed for fundamentals any more.
- The Tracked budget reads the daily quota of the provider that leads fundamentals and names it. Yahoo Finance's daily ceiling doubles to 4,000 calls.
- The financial statements tab names the providers of the stored rows instead of always saying Alpha Vantage.

#### Removed
- Alpha Vantage and FMP: gateways, registrations, integration rows and their stored keys (migrations `20260916130000` and `20260916140000`, irreversible). There is no fallback behind Yahoo for fundamentals.

### Observability moved inside the instance (2026-08-28)

#### Added
- Internal error tracker ([ADR-020](docs/architecture/adr/0020-internal-error-tracker.md)): unhandled exceptions from requests and jobs are recorded in `error_events` through a `Rails.error` subscriber, grouped by exception class plus the first application frame, and read at `/admin/errors`. Request params are filtered at the point of write; rows are purged after 30 days.
- `developer_mode` instance switch, beside `maintenance_mode`, gating the errors screen and its hub row — never the recording.

#### Removed
- Sentry (`sentry-ruby`, `sentry-rails`, its initializer, the `ApplicationController` hook and every `SENTRY_*` reference in the deploy config, workflow, `.env.example` and runbook). The instance no longer needs an external account to answer "why did that 500 happen". `CheckSyncHealthJob` keeps the two channels that already reached the owner.

### 2.0 pivot — self-hosted single-user tracker (shipped to production 2026-08-23)

Stockerly pivoted from a multi-user closed-beta fintech app to a self-hosted,
single-user asset tracker after the closed beta failed on UX grounds. See
[ADR-0010](docs/architecture/adr/0010-pivot-to-self-hosted-single-user-tracker.md)
.

#### Changed
- Reframed the product as a self-hosted single-user tracker (MXN/USD correct, no aggregators). `Identity` collapsed to single-user login/setup; `Notifications` shrank to in-app only.

- Multi-key API rotation retired in favour of one key per provider ([ADR-015](docs/architecture/adr/0015-one-api-key-per-provider.md)): four providers' terms prohibit using multiple credentials to exceed a free tier. `KeyRotation` → `ApiKeyResolver`.
- Copy moved into Rails I18n (`config/locales/es-MX.yml`, single locale, managed with `i18n-tasks`), adopted surface by surface with the redesign ([ADR-0011](docs/architecture/adr/0011-adopt-i18n-for-the-2.0-redesign.md), superseding ADR-0007).

#### Removed
- Multi-user surface: public registration and email verification. **The first-boot Setup Wizard stays** — `Identity::UseCases::CreateFirstAdmin` is now the only way the single account is created, and `Identity::Events::FirstAdminCreated` replaced `UserRegistered` as the trigger for portfolio and alert-preference creation.
- Most of the `Administration` multi-user surface: invite-by-code system and user management.
- The "AI Intelligence" LLM integration seed (multi-provider gateway) — dropped, never a real feature. No LLM code remains in the tree.
- Models backing the deleted surface (invite codes, remember tokens, email events, user activity).
- Retired data providers Polygon.io and CNN, gateway and integration rows together (`db/migrate/20260826210000_remove_retired_integrations.rb`). Ten concrete gateways remain.
- The standalone `/market` listing, `/news` and `/earnings` screens (D31) and `/admin/assets` (D9) — earnings moved to a tab on each asset page, and the catalogue is managed from `/tracked`.

### Added

- **site:** add a Spanish version and a language switch
- mark the hub row that leaves the product
- **site:** add the OSS landing page for GitHub Pages
- **release:** generate the changelog entry from the commit log
- **design:** ui-kit 0.4.0 — promote NavRow and SwitchRow
- **design:** ajustes flow — one hub, no admin zone
- **design:** consolidado — patrimonio, equity curve, ¿valió la pena?
- **design:** promote Segmented to ui-kit 0.3.0, re-vendor activos
- **design:** activos flow — three-tier ladder + capture sheet
- **design:** asset · Mi posición mode (portfolio lens)
- **design:** cockpit flow — panorama, states, and asset Análisis detail
- **design:** bootstrap Pencil design system + onboarding & auth flows
- **onboarding:** treat CoinGecko as key-requiring (Demo key lifts rate limits)
- **onboarding:** group data sources (key-needed first) + link every source
- **onboarding:** show each provider's purpose + where to get its API key
- **ops:** Resend webhooks → EmailEvent table (invite delivery tracking) (#179) (#186)
- **observability:** UserActivity table + event subscriptions for feature usage (#172) (#187)
- **ops:** CheckSyncHealthJob — proactive Sentry alert on stale syncs (#173) (#185)
- **profile:** 2-col, IdentityCard, theme, sessions, 3-channel prefs (#146) (#156)
- **dashboard:** Stockerly-2.0 design pass for sidebar + main grid (#143) (#154)
- **auth:** password recovery — centered card + 5 dedicated states (#147) (#158)
- **trades:** filter strip, footer totals and inline delete-confirm (#145) (#153)
- **market:** asset detail 'Acerca de la empresa / Ficha' block (#144) (#155)
- **design:** Lumen palette migration in application.css (#142) (#152)
- **admin:** Stockerly-2.0 assets catalogue — es-MX (#137)
- **admin:** Stockerly-2.0 users list — es-MX (#135)
- **admin:** Stockerly-2.0 /admin/integrations — es-MX (#136)
- **admin:** Stockerly-2.0 /admin panel — es-MX (#134)
- **admin:** Stockerly-2.0 /admin/settings — es-MX + audit log (#138)
- **admin:** Stockerly-2.0 system log viewer — es-MX (#139)
- **alerts:** bmv_holiday + cete_auction rule types (#94 follow-up) (#133)
- **market:** Stockerly-2.0 asset detail — adaptive by type, observations-first (#93) (#132)
- **alerts:** Stockerly-2.0 + MX-aware rule types (#94) (#131)
- **earnings:** Stockerly-2.0 + BMV via Yahoo (#100) (#128)
- **notifications:** Stockerly-2.0 inbox + es-MX (#101) (#127)
- **trades:** Stockerly-2.0 design pass for /trades — currency-aware + es-MX (#98) (#118)
- **profile:** Stockerly-2.0 design pass for /profile — settings only + es-MX (#97) (#121)
- **market:** Stockerly-2.0 design pass for /market — MX-first + es-MX (#92) (#120)
- **auth:** password recovery flow es-MX — closes auth family (#99) (#119)
- **portfolio:** Stockerly-2.0 design pass — Lumen + mixed MXN+USD + es-MX (#91) (#117)
- **dashboard:** Stockerly-2.0 design pass — Lumen + MX-first KPIs + es-MX (#90) (#116)
- **auth:** rewrite /register es-MX + Art. 8 NLFPDPPP express consent (#96 + B-03) (#112)
- **auth:** rewrite /login in es-MX (#95) (#111)
- **legal:** rewrite Risk Disclosure to remove false leverage/margin claims (B-02) (#109)
- **legal:** rewrite Terms of Service in es-MX with CDMX jurisdiction (B-01) (#108)
- **legal:** update Privacy + add ARCO procedure for NLFPDPPP compliance
- **identity:** /welcome + /help + /report-bug, replace wizard [#77]
- **identity:** invite-by-code system for closed beta [#74]
- **identity:** rewrite /privacy as LFPDPPP-compliant notice [#73]
- **audit:** trivial handlers for 5 user/admin-actor events [#35]
- **market_data:** Queries namespace with 4 read APIs [#33]
- **market:** Recent Observations block on asset detail [#40]
- **dashboard:** Notable Observations Turbo Frame (user-filtered) [#40]
- **market_data:** DetectTechnicalObservationsJob + schedule [#40]
- **market_data:** DetectTechnicalObservations use case [#40]
- **market_data:** TechnicalIndicators domain calculator [#40]
- **market_data:** TechnicalObservation model + migration [#40]
- **dashboard:** surface Upcoming Events for CETES maturity [#29]
- **trading:** NotifyApproachingMaturities + daily job [#29]
- **trading:** persist maturity_date on fixed-income positions [#29]
- **trading:** contract accepts maturity_date for fixed_income [#29]
- **trading:** add maturity_date column to positions [#29]
- **design:** add unified _kpi_card partial with semantic tokens
- **trading:** tag UpcomingDividend with native currency
- **trading:** thread preferred_currency through dashboard use cases
- **trading:** historical-FX cost basis in PortfolioSummary
- **trading:** make Portfolio aggregates currency-aware
- **trading:** add currency column to portfolio_snapshots
- **trading:** fx_rate backfill rake + extract FxRateResolver (#51)
- **trading:** capture FX rate at trade execution (#49)
- **trading:** add Asset.currency column with country-based backfill (#46)

### Fixed

- **site:** make the language switch reachable, pressable and announced
- **site:** stop claiming every provider has a free tier
- **admin:** say "cerca del límite" beside the quota figure
- hide controls over nothing and move Avisos to Ajustes
- **trading:** drop the currency the radar's rows do not share
- **onboarding:** ask for Banxico before the other five keys
- **identity:** give the recovery codes a frame with one way out
- **onboarding:** count steps finished, not the one on screen
- **admin:** repair Mission Control jobs 401 + link it from Settings
- **admin:** keep current page on asset row actions + repair pagy styling
- **notifications:** route earnings + maturity reminders through CreateNotification
- **security:** patch CVE gems + service-worker URL host check (#207)
- **identity:** harden InviteCode flow — enumeration + expiration (#170) (#184)
- **brand:** fingerprint logo assets to defeat CDN cache (#167)
- **brand:** match Stockerly-2.0 canonical glyph for header + favicon (#161) (#162)
- **legal:** apply Gemini review on PR #110
- **trading:** TakeSnapshotsJob converts mixed-currency positions before summing
- **docs:** apply Gemini review on PR #89
- **docs:** also update qa.md screenshots note (missed in last commit)
- **docs:** apply Gemini review on PR #88
- **docs:** apply Gemini review on PR #86
- **docs:** apply Gemini review on PR #85
- **docs:** apply Gemini review on PR #84
- **docs:** apply Gemini review on PR #82
- **docs:** apply Gemini review on PR #79
- **design:** close brand drifts surfaced by Gemini review [#68]
- **design:** apply text-X-fg dark:text-X consistently on Gemini review [#37]
- **design:** apply Gemini review on PR #67 — a11y + token-pattern fix
- apply Gemini review on PR #66 (3 of 4 comments)
- **audit:** apply Gemini review on PR #65 — consistency + no-op gate
- apply Gemini review on PR #64
- **design:** apply Gemini review on PR #63 — a11y + consistency
- **market_data:** apply Gemini review on PR #62
- **trading:** apply Gemini review on PR #61
- **market_data:** SyncCetes no longer overwrites Asset.maturity_date [#29]
- **design:** apply Gemini review on PR #58
- **trading:** apply Gemini review on PR #57
- **market_data:** restore FK in down migration of portfolio_insights
- **design:** crop wordmark.svg viewBox to remove right-side dead space

### Changed

- **ci:** split the suite across four runners
- **ci:** skip coverage in the pull-request gate
- **site:** give the page a hierarchy instead of one repeated card
- **kit:** retire the info token family
- **brand:** inline the wordmark instead of fetching it
- **auth:** shrink the auth card to the form
- **design:** pay cockpit's debt — D10 money format, dead code, kit 0.3.0
- **market-data:** simplify asset sync status to user-controlled binary
- delete admin/users management (multi-user surface)
- delete remember_token — 'remember me' + active-sessions UI
- delete verify-email feature (dead after registration removal)
- delete multi-user registration + invite_code surface
- drop user_activity — beta usage-audit telemetry (#172), nothing reads it
- drop email_event — beta-only Resend delivery tracking, no place single-user
- **market-data:** rename TrendScore labels to descriptive vocab [#70]
- **design:** migrate dashboard + portfolios + shared + earnings + components [#37]
- **design:** migrate news/index + admin/onboarding/complete to tokens [#37]
- **design:** migrate market views to semantic tokens [#37]
- **design:** migrate auth pages to semantic tokens — setup + password_resets [#37]
- **design:** apply font-display to headings globally via CSS rule [#37]
- **design:** remove text-X-fg/N opacity hacks per WCAG-AA pattern [#37]
- **design:** S05 slice — semantic tokens migration [#37]
- migrate 3 remaining use cases to SimpleUseCase [#38]
- **alerts:** migrate 3 single-mutation use cases to SimpleUseCase [#38]
- **identity:** migrate 3 pure-read use cases to SimpleUseCase [#38]
- **trading:** FxRateResolver delegates to EnsureFreshFxRate [#33]
- **trading:** AssembleDashboard reads MarketData via Queries [#33]
- **design:** migrate admin dashboard to semantic tokens [#37]
- **design:** migrate _log_severity_badge to semantic tokens [#37]
- **design:** migrate _status_badge to semantic tokens [#37]
- **admin:** migrate admin_kpi_card → kpi_card
- **dashboard:** migrate stat_card → kpi_card
- **trading:** drop Position USA-centric scopes + delegate currency to Asset (#50)
- rubocop bracket spacing on the two early drop migrations
- **onboarding:** add horizontal padding to the Launch CTA
- rubocop autocorrect on remember_token removal

### Documentation

- repoint four README artboards at files that exist
- **vision:** drop the stale non-goal on OSS contributors
- describe the release flow the workflow implements
- teach the contribution flow branch protection actually wants [#465]
- show the app that exists, not the beta it used to be [#465]
- **adr:** adopt I18n and separate the token contract from theme values
- **design:** export the 13 artboards as the review artifact
- 2.0 live in prod — session handoff status + cutover bitacora
- add 2.0 production cutover runbook (wipe + deploy)
- keep api_key_pool multi-key (rate-limit workaround) — cancel the rework
- close Tier 1 dead-code cleanup, log the gem-audit correction
- api_key_pool rework keeps the admin UI (deploy-and-forget), single-key not ENV
- capture editorial-source opt-in idea (defer until after api_key_pool rework)
- log notification fix, dead-code sweep, and onboarding polish
- mark notification fix done, re-scope remaining Phase 3 as deferred polish
- log multi-user surface removal complete in bitacora/todo
- log registration-surface delete in bitacora
- log email_event + user_activity deletes in bitacora/todo
- reconcile stale claims — P0 fixed, api_key_pool is plumbing not delete
- add GETTING_STARTED.md and fix local-run README inaccuracies
- **s12:** fix issue-number mapping in scope.md (#180)
- **sprints:** open S12 — trust-safety-and-visibility (#178)
- **sprints:** open S11 — visual-truth-and-completion (#151)
- **sprints:** open S10 — design completion + first beta invite + bug triage (#126)
- **sprints:** open S09 design-pass — Stockerly-2.0 on S08 foundations (#115)
- **legal:** document Art. 16 domicile disclosure as conscious exception (ADR-008)
- **sprints:** apply Gemini review on PR #106
- **sprints:** open S08 beta-readiness — compliance blockers + cost-basis P0 + auth revamps
- add design-workflow WIP memory + mark /welcome ready
- **ops:** add beta support runbook [#78]
- **design:** add Claude Design handoff bundle [#81]
- **sprints:** open S07 beta-prep with goal/scope/log
- **design:** trim components.md from 821 to 155 lines [#68]
- **market:** replace Upside/Downside with neutral Target Δ% label [#36]
- **market:** replace prescriptive TrendScore buckets with descriptive labels [#36]
- **sprint:** open S06 visual-coherence — #36 + #37 final slice + #68
- **design:** memorialize -fg pattern + F&G heatmap exception [#37]
- CLAUDE.md amendment + conventions guide for ADR-006 [#38]
- **adr:** write ADR-006 SimpleUseCase + base class [#38]
- **claude:** amend Cross-Context Communication per ADR-002 [#33]
- **sprint:** log #29 implementation deviations from DoD
- **adr:** apply Gemini review on PR #60
- **adr:** write ADR-002 Trading↔MarketData boundary
- **sprints:** open Sprint 3 — jtbd-alignment
- **vision:** fix JTBD count in audience H1 (5 → 6)
- **sprints:** open Sprint 2 — truth-foundation
- **claude:** fix bounded context count (5 → 6, add Notifications)
- **retro:** sync SHA refs with rebased history
- translate Sprint 1 artifacts to English + add retro
- **sprints:** add sprint protocol + template
- **research:** close Sprint 1 Step 6 — code audit 2026-05-14
- restructure — archive aspirational specs, create vivo skeleton
- **research:** add expert panel v2 — 8 Core + 8 Situational with profiles
- **identity:** rewrite with anti-patterns + brutal-honesty mandate
- close Sprint 1 Step 2 — vision foundation + ADR-001
- **vision:** add JTBD #6 (technical zones) + descriptive-language rule
- **vision:** define audience as beta cerrada (≤20), drop fiscal scope

### Maintenance

- **devcontainer:** persist shell history, and reap zombies with tini
- **deps:** bump sentry-rails from 6.6.2 to 6.7.0
- **deps:** bump csv from 3.3.5 to 3.3.6
- **deps:** bump sentry-ruby from 6.6.2 to 6.7.0
- **deps:** bump bootsnap from 1.24.6 to 1.25.0
- **docs:** remove pre-pivot docs, fix dead refs for 2.0
- **market-data:** drop dead "AI Intelligence" LLM integration seed
- remove unused money-rails + image_processing gems
- replace stale closed-beta + email-verification copy
- remove dead helper methods + two orphan events
- remove dead use cases, skeleton helper, and orphan partials
- remove dead welcome mailer (caller deleted with registration)
- untrack .mcp.json (local-only, gitignore it)
- kick off 2.0 evolve — bitacora, todo, ignore redesign/
- **deps:** bump crass to 1.0.7 (fixes ReDoS/DoS advisories)
- **deps:** bump actions/cache from 5 to 6
- **deps:** bump image_processing from 1.14.0 to 2.0.2 (#193)
- **devcontainer:** wire local agent tooling (personal-safe)
- **ops:** consolidate hardcoded support email + document LFPDPPP routing check (#169) (#182)
- close S11 — retro + qa + log final (#160)
- **mailers:** bug-report mailer es-MX subject + logo regression spec (#149) (#159)
- **market:** translate StatementsHelper line items to es-MX (#148) (#157)
- **brand:** regenerate live SVG assets from canonical brand kit (#140)
- close S10 — retro + qa + log final (#141)
- **invite-prep:** navbar es-MX + beta-invite checklist + e2e smoke (#125) (#130)
- **design:** logo audit + canonical wordmark + es-MX mailers (#124) (#129)
- close S09 — retro + qa + log final (#123)
- close #113 — i18n deferred, document 3-zone language rule in CLAUDE.md (#122)
- close S08 — retro + qa + log final + memory updates (#114)
- add parallel-research-workflow memory + gitignore .research/
- S07→S08 inter-sprint cleanup (4 carry-overs)
- gitignore .local/ for mockups + design-assets memory
- **audit:** exclude border-{l,r,t,b,x,y}-N width utilities from color count
- **audit:** exclude app/views/legal/ from ADR-001 violations count
- **audit:** exclude ADR-002 sanctioned reads from cross-context-leaks regex
- **events:** drop FxRatesRefreshed — system-driven, no audience [#35]
- **events:** delete 5 ghost event classes [#35]
- **design:** delete legacy stat_card + admin_kpi_card partials
- **admin:** remove AI Intelligence section from admin panel
- **market_data:** remove LLM core (gateway + contracts + model + table)
- **market_data:** remove news sentiment analysis pipeline
- **market_data:** remove AI Fundamental Health Check
- **market_data:** remove AI Earnings Narrative
- **market_data:** remove AI Insight from dashboard
- **specs:** remove specs for archived features
- **alerts:** drop archived enum values + clean orphan rows
- **alerts:** remove concentration_risk alert rule
- **alerts:** remove sentiment_above / sentiment_below alert rules
- **trading:** remove ConcentrationAnalyzer (HHI Concentration)
- **trading:** remove TWR benchmark comparison
- **trading:** remove Risk Metrics (Sharpe / drawdown / volatility)
- **design:** Brand Discovery v1 — Lumen palette + focal-frame logo + catalog (#54)
- **public:** remove fake landing, trends, open_source + clean auth fake copy (#53)
- **admin:** capture currency on admin asset creation + remove gateway leak (#52)
- **deps:** bundle update + GH actions + supersede stale dependabot PRs (#48)
- remove unused Claude Code Review workflows (#47)
- remove unused designs/ folder and stale CLAUDE.md reference
- **github:** setup issue templates, PR template, workflow doc
- bootstrap claude memory system for revamp

### Testing

- **trading:** multi-currency calculator audit — no bug found, regression guard added (#168) (#181)
- **trading:** consolidate mixed-currency snapshot specs into one (Gemini review)
- **market:** update analyst_target specs to assert neutral copy [#36]
- **support:** db query-counter idiom + N+1 guard on hot loop [#33]
- **notification:** pin maturity_reminder in enum spec [#29]
- **trading:** mixed MXN+USD portfolio integration spec

### CI

- go back to one test job, now that nothing serialises the gate
- answer the merge queue
- **pages:** stamp the version instead of refusing to publish
- **pages:** refuse to publish a page that names the wrong version
- publish site/ to GitHub Pages
- cut releases from a dispatch, not from seven manual steps
- **deploy:** apply Kamal conventions — image fix, workflow_dispatch action, aliases

## [0.1.0-rc1] - 2026-03-07

Hardened for public deployment. Registration and maintenance controls, admin
settings panel, and CI fixes since the alpha.

### Added
- Admin Settings page with toggle controls for site-wide configuration
- Maintenance mode (503 page for non-admin users, admin-exempt)
- Registration toggle via SiteConfig (close/open public sign-ups)
- Honeypot anti-bot field on registration form
- `SiteConfig` model for persistent key/value site settings
- Navigation links between app and admin areas
- Screenshots gallery in README
- CI badges for security, coverage, PostgreSQL, and PRs welcome

### Changed
- Seeds no longer create a default admin user (use Setup Wizard instead)
- README simplified to single hero screenshot with collapsible gallery

### Fixed
- CI FrozenError caused by Zeitwerk conflict with `lib/stockerly/version.rb`

## [0.1.0-alpha] - 2026-03-07

First public alpha release. All core features are functional with ~2080 specs
and ~94% test coverage.

### Added

#### Platform & Architecture
- Pragmatic DDD + Hexagonal Architecture with 6 Bounded Contexts (Identity, Trading, Alerts, Market Data, Administration, Notifications)
- EventBus for cross-context communication with sync and async handlers
- Railway-oriented programming with dry-monads (Success/Failure) in all Use Cases
- Dry::Validation contracts for input validation at system boundaries
- Hotwire-native frontend (Turbo Drive, Frames, Streams + Stimulus controllers)
- Tailwind CSS 4 with custom fintech theme (primary `#004a99`, Inter font, Material Symbols)
- PWA support with offline fallback, service worker caching strategies, and installable manifest

#### Identity & Auth
- Registration with email verification (soft block banner)
- Login with `has_secure_password` (bcrypt, no Devise)
- Password reset via `generates_token_for :password_reset`
- Session security: 12-hour absolute expiry, 30-minute inactivity timeout
- Admin role with `require_admin` guard
- First-run Setup Wizard for admin onboarding (API keys, asset selection, initial sync)

#### Trading & Portfolio
- Trade execution (buy/sell) with position management and `with_lock` concurrency
- Trade editing (30-day guard) and soft delete (`discarded_at` audit trail)
- Portfolio dashboard with allocation donut charts (by sector and asset type)
- Period returns calculator (1D, 1W, 1M, 3M, 6M, 1Y, YTD, ALL) from snapshots
- SVG performance chart with period return pills
- Time-Weighted Return (TWR) benchmarking against S&P 500, NASDAQ, Dow Jones
- Risk metrics: annualized volatility, Sharpe ratio (vs CETES 28D), max drawdown
- Concentration alerts with HHI (Herfindahl-Hirschman Index) risk levels
- Position annotations (notes + labels)
- Weekly Insight report with observational language (no prescriptive advice)

#### Market Data & Integrations
- Multi-provider gateway architecture with GatewayChain and circuit breakers
- Polygon.io: real-time prices, historical data, news feed, earnings, batch stock quotes
- Alpha Vantage: fundamentals (OVERVIEW + financial statements), bi-weekly sync
- CoinGecko: crypto prices and market data (unified 5-min interval)
- FMP (Financial Modeling Prep): fundamentals fallback via GatewayChain
- Banxico SIE API: CETES rates with yield-to-maturity calculation
- FX rates for multi-currency support
- DataSourceRegistry with EventBus pattern for provider management
- RateLimiter (proactive per-minute/per-day) + CircuitBreaker (reactive on failures)
- API key pool with KeyRotation (least-used strategy)
- Adaptive scheduling with cache-backed exponential backoff

#### Market Intelligence
- 5-factor TrendScore: RSI (30%), Momentum (20%), MACD (20%), Volume (15%), EMA Crossover (15%)
- Graceful degradation: 2-factor fallback for assets with < 35 price closes
- TrendScore factor breakdown tooltip on market listings
- Fear & Greed Index (Alternative.me + CNN) with historical SVG chart and sub-indicators
- Market indices card with sparklines (S&P 500, NASDAQ, Dow Jones, IPC, VIX)
- Asset detail page with adaptive tabs (7 for stocks, 2 for crypto)
- FundamentalCalculator (D/E, TTM, CAGR) with FundamentalPresenter (live P/E, P/B, P/S)
- P/E ratio history chart (inline SVG polyline)
- Earnings calendar with beat/miss badges, EPS bar charts, and earnings detail page
- Analyst target price card with upside/downside % and 52-week range bar
- Volume bars on price charts

#### Alerts
- Price-based alerts (above/below thresholds)
- Sentiment alerts (Fear & Greed above/below)
- Volume spike detection (threshold x 5-day average)
- Concentration risk alerts (portfolio-level with `PORTFOLIO` sentinel)
- Cooldown system (`cooldown_minutes` + `last_triggered_at`)

#### Dividends & Splits
- Dividend tracking from FMP with upcoming payouts on portfolio tab
- Stock split detection with automatic position adjustment (shares x ratio, cost / ratio)
- SplitDetected event with async AdjustPositionsOnSplit handler

#### News
- News feed from Polygon with watchlist and ticker filtering
- Compact news cards with ticker badges

#### AI Intelligence (Phase 22)
- Multi-provider LLM gateway (Anthropic + OpenAI API formats)
- Custom `base_url` support for SheLLM, Ollama, Together, or any compatible endpoint
- Portfolio insight generator with data anonymization
- News sentiment analysis (batch, max 10 articles)
- Fundamental health checks with 7-day cache
- Earnings narrative generator
- LLM response validation via Dry::Validation contracts
- Purely optional: app works without any AI provider configured

#### Administration
- Admin dashboard with asset CRUD, user management, system logs
- Integration management with rate limit usage bars and API key pool UI
- Mission Control Jobs dashboard at `/admin/jobs`
- System health monitoring (Solid Queue depth, Solid Cache stats, circuit breaker status)
- Sync issue tracking with auto-retry and 7-day auto-disable
- Daily API budget enforcement with atomic PostgreSQL counters

#### UX & Performance
- Skeleton loader component with CSS shimmer animation
- Lazy-loaded Turbo Frame tabs (Earnings, Statements)
- Dashboard lazy loading (news feed + trending as separate endpoints)
- Standardized empty state component across all views
- Fragment caching (Russian doll for watchlist, time-based for static sections)
- TradingView Advanced Chart widget (lazy-loaded via IntersectionObserver)
- Global search modal with async fetch, 300ms debounce, keyboard navigation

#### Security & Operations
- Rate limiting on all sensitive endpoints (Rails 8.1 native `rate_limit`)
- Audit logging for login, login failure, and password change events
- IDOR protection tests across controllers
- Structured logging with lograge (JSON, user_id + IP per request)
- Brakeman static analysis + Bundler Audit in CI
- Honeybadger error tracking integration
- `/health` JSON endpoint (ok/degraded/critical, 503 on critical for Kamal)
- Kamal 2 deployment with Cloudflare Tunnel (zero inbound ports)

#### Developer Experience
- Devcontainer with Docker-outside-of-Docker for consistent environments
- CI pipeline: RuboCop + Bundler Audit + Importmap Audit + Brakeman + RSpec
- Pre-commit hooks for secret leak prevention
- ~2080 RSpec specs with ~94% line coverage (branch coverage enabled)

[Unreleased]: https://github.com/rodacato/stockerly/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/rodacato/stockerly/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/rodacato/stockerly/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/rodacato/stockerly/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/rodacato/stockerly/compare/v0.1.0-rc1...v0.2.0
[0.1.0-rc1]: https://github.com/rodacato/stockerly/compare/v0.1.0-alpha...v0.1.0-rc1
[0.1.0-alpha]: https://github.com/rodacato/stockerly/releases/tag/v0.1.0-alpha
