# Deployment Guide

Stockerly deploys to a Hetzner VPS using **Kamal 2** with **Cloudflare Tunnel** for traffic routing and SSL.

## Architecture

```
Internet → Cloudflare (SSL termination)
              |
              v
         Cloudflare Tunnel (encrypted)
              |
              v
         Hetzner VPS
              |
         cloudflared → localhost:80 (kamal-proxy) → web:3000 (Puma)
                                                  → PostgreSQL (accessory)

         job role (Solid Queue worker, same host, no inbound traffic)
```

Two Kamal roles run on the same host: `web` (Puma, behind kamal-proxy) and `job` (a Solid Queue
worker started with `rails solid_queue:start`). Only `web` is reachable through the tunnel.

No inbound ports 80/443 needed on the server. Only SSH (22) is open for Kamal deployments.

## Prerequisites

- Your own fork of the repository: the workflows, secrets and image registry below belong to it
- Hetzner VPS (Ubuntu 22.04+, minimum 2GB RAM)
- GitHub account (GHCR is used as the container registry)
- Cloudflare account with the domain added

## 1. Provision the Server

```bash
ssh root@YOUR_SERVER_IP < bin/provision-server
```

> **Note:** The provision script runs as root but creates a `deploy` user with Docker access.
> All subsequent SSH access (Kamal, manual operations) uses the `deploy` user.

This installs:
- Docker
- cloudflared
- `deploy` user (with Docker group access)
- UFW firewall (only port 22 open)
- 2GB swap
- Automatic security updates

### 1b. Authorize your SSH key for the `deploy` user

The script creates `deploy` but **does not install any key for it** — that step is yours, and its
closing output says so. Skip it and every later `bin/kamal` command fails to connect, because
`config/deploy.yml` sets `ssh.user: deploy`.

```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub deploy@YOUR_SERVER_IP
```

If `deploy` has no password (the usual case), append the key as root instead:

```bash
ssh root@YOUR_SERVER_IP 'mkdir -p /home/deploy/.ssh && cat >> /home/deploy/.ssh/authorized_keys \
  && chown -R deploy:deploy /home/deploy/.ssh && chmod 700 /home/deploy/.ssh \
  && chmod 600 /home/deploy/.ssh/authorized_keys' < ~/.ssh/id_ed25519.pub
```

Verify before continuing: `ssh deploy@YOUR_SERVER_IP 'docker ps'`.

The **private** half of this same key is what goes into the `SSH_PRIVATE_KEY` secret in step 3.

## 2. Create Cloudflare Tunnel

1. Go to [Cloudflare Zero Trust](https://one.dash.cloudflare.com) > **Networks** > **Tunnels**
2. Click **Create a tunnel** > select **Cloudflared**
3. Name it `stockerly` and click **Save tunnel**
4. Copy the **tunnel token** (starts with `eyJ...`)
5. SSH into your server and install the tunnel:

```bash
ssh root@YOUR_SERVER_IP
cloudflared service install <TUNNEL_TOKEN>
```

6. Back in Cloudflare dashboard, add a **Public hostname**:

| Field | Value |
|---|---|
| Subdomain | `stockerly` |
| Domain | `example.com` — together, the hostname you set as `APP_HOST` |
| Type | `HTTP` |
| URL | `localhost:80` |

7. Go to **SSL/TLS** settings for `example.com` and set encryption mode to **Full**

The tunnel is now running as a systemd service and will auto-start on reboot.

## 3. Set Up the GitHub Environment

Go to **GitHub repo > Settings > Environments > New environment** and create `production`.

Add each row under **Secrets** or **Variables**, as the *Kind* column says. Secrets are masked in
the workflow logs; variables are printed in plain text, and this repository's logs are public.

| Name | Kind | Required | How to get it |
|---|---|---|---|
| `HOST_IP` | secret | yes | Your Hetzner server IP. A secret, not a variable: Kamal and `ssh-keyscan` print it |
| `SSH_PRIVATE_KEY` | secret | yes | Private SSH key whose public half you installed for `deploy` in step 1b |
| `POSTGRES_PASSWORD` | secret | yes | Generate with `openssl rand -hex 32` |
| `SECRET_KEY_BASE` | secret | yes | Generate with `bin/rails secret` |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | secret | yes | `bin/rails db:encryption:init` prints all three at once |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | secret | yes | idem |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | secret | yes | idem |
| `APP_HOST` | variable | yes | Public hostname (`stockerly.example.com`). Kamal's proxy host, the Rails Host allowlist, mail links and the mail sender (`noreply@APP_HOST`) all derive from it. The deploy stops before Kamal runs without it, and the app refuses to boot |
| `RESEND_API_KEY` | secret | no | From the Resend dashboard |
| `METRICS_TOKEN` | secret | no | Generate with `openssl rand -hex 32` — enables the Prometheus endpoint |
| `METRICS_ENABLED` | variable | no | Master switch for the Prometheus endpoint (see [Prometheus Metrics](#prometheus-metrics-optional)) |
| `VAPID_PUBLIC_KEY` | secret | no | `bin/rails stockerly:vapid_keys` prints a pair — enables push notifications |
| `VAPID_PRIVATE_KEY` | secret | no | idem, from the same run as the public half |
| `VAPID_SUBJECT` | variable | no | Contact the push service reaches you at; the default is in `app/contexts/notifications/domain/web_push_delivery.rb` |

Nothing else is read. `DATABASE_URL` is built by `.kamal/secrets` from `POSTGRES_PASSWORD`, and
provider API keys are entered in **Admin > Integrations**, not here.

> **The VAPID pair is generated once and kept.** Replacing it invalidates every browser
> subscription already recorded, and each device has to be re-enabled by hand from **Ajustes >
> Avisos en el teléfono**. With neither key set the switch is not rendered at all.

> **The encryption keys are not optional and Kamal will not tell you they are missing.**
> `.kamal/secrets` resolves every entry as `NAME=$NAME`, so an unset variable becomes the **empty
> string** rather than a `Missing secret` error. Deploying without them boots an app with empty
> encryption keys, and every provider API key saved afterwards through **Admin > Integrations** is
> written under those empty keys — unrecoverable once you set the real ones. Generate them once with
> `bin/rails db:encryption:init` and keep them forever; rotating them orphans existing ciphertext.

The same silent-empty behaviour applies to the optional rows: no warning, the feature is just
absent. Error tracking is not among them — it runs inside the instance and needs no key
(ADR-020).

> **Note:** The registry uses GHCR (GitHub Container Registry) with `GITHUB_TOKEN` — no Docker Hub credentials needed.

## 4. First Deploy (kamal setup)

The first deploy needs `kamal setup` to bootstrap kamal-proxy and accessories. It runs in GitHub
Actions, like every other deploy:

1. Generate the encryption keys locally with `bin/rails db:encryption:init` and store them in the
   Environment (step 3), along with every other required row.
2. **Actions > Deploy > Run workflow**, from `master`, with `action` set to `setup`.

This will:
- Install kamal-proxy on the server (listens on port 80)
- Start the PostgreSQL accessory container
- Build and push the Docker image
- Deploy the app

After this, verify at `https://$APP_HOST`

### Emergency: setup from the host

Only when Actions cannot run it. Every secret and variable the deploy reads has to be exported in your shell, with the same values
as the Environment — `.kamal/secrets` turns a missing one into an empty string without a word.
Of these, only the three `ACTIVE_RECORD_ENCRYPTION_*` keys are checked by name when the app boots:

```bash
export KAMAL_REGISTRY_PASSWORD=your-github-pat   # GitHub PAT with packages:write scope
export GITHUB_REPOSITORY=<owner>/stockerly
export GITHUB_ACTOR=<owner>
export HOST_IP=YOUR_SERVER_IP
export APP_HOST=stockerly.example.com
export SECRET_KEY_BASE=...
export POSTGRES_PASSWORD=...

# Required — Kamal does NOT fail if one is missing, but the app does not boot.
export ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=...
export ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=...
export ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=...

# Optional — each is silently absent if unset
export RESEND_API_KEY=...
export METRICS_TOKEN=...
export METRICS_ENABLED=true   # only with METRICS_TOKEN
export VAPID_PUBLIC_KEY=...
export VAPID_PRIVATE_KEY=...
export VAPID_SUBJECT=mailto:you@example.com

bin/kamal setup
```

## 5. Initial Setup

After the first deploy, visit `https://$APP_HOST/setup` to run the **Setup Wizard**. It is only accessible when no users exist in the database and will:

1. Create your admin account (name, email, password)
2. Bootstrap platform defaults (site config, integrations, market indices)
3. Ask for something you already own, how to be told, and two-factor. API keys go in *Ajustes → Fuentes de datos* whenever you want them

> **Note:** Seeds (`db/seeds.rb`) are **not** run in production — the Setup Wizard handles all bootstrapping.

> **There is no registration.** The pivot to a single-user tracker (ADR-010) deleted the sign-up
> route along with the rest of the multi-user surface; there is no toggle for it anywhere. `/setup`
> is the only path that creates an account, and it stops answering as soon as one exists.

Once the Banxico key is configured, seed the two series it serves — the FX history, so a backdated
trade values at its own day's rate, and the CETES auction curve, which is what a position is
compared against:

```bash
bin/kamal app exec --reuse --roles web 'bin/rails data:backfill_fx_history'
bin/kamal app exec --reuse --roles web 'bin/rails data:backfill_cetes_history'
```

The first is one request for the whole USD/MXN FIX back to 1991; the second is one per CETES term,
four in total against Banxico's thousand a day, reaching back to 1978. Both are idempotent — re-run
either any time a gap appears.

**`--roles web` is not optional either.** This instance runs `web` and `job`, and `app exec` without
a role runs the command on **both** — the same backfill twice, doubling every provider request for
rows the second run then discards as duplicates.

**`--reuse` is not optional.** Without it Kamal starts a fresh container, which needs a registry
login, which needs `KAMAL_REGISTRY_PASSWORD` — a token that lives in CI and not on your machine.
The quotes around a task with arguments are not optional either: `[` and `]` are shell globs.

### Starting over from an empty database

Only when you mean to destroy every trade, alert and encrypted provider key on the instance —
there is no undo. Settings → *Mi respaldo* downloads the trades and everything the owner wrote; the
trades file goes back through the importer, the rest is for keeping. The entrypoint runs `bin/rails db:prepare` on boot,
which rebuilds an *empty* database to the current schema but will not wipe an existing one, so
the database is dropped and recreated first:

```bash
bin/kamal app stop
ssh deploy@YOUR_HOST 'docker exec stockerly-postgres dropdb -U stockerly --if-exists --force stockerly_production && docker exec stockerly-postgres createdb -U stockerly -O stockerly stockerly_production'
bin/kamal deploy
```

The Solid Queue / Cache / Cable databases are separate (`*_queue`, `*_cache`, `*_cable`); if they
carry stale state, recreate them the same way — otherwise `db:prepare` handles them. On the next
boot the instance has no users, so it answers at `/setup` again.

## 6. Subsequent Deploys

`.github/workflows/cd-deploy.yml` triggers on **push to the `production` branch** — not `master`.
Merging to `master` runs CI and nothing else; production only moves when you advance `production`
to a commit already on `master`:

```bash
git fetch origin && git push origin origin/master:production
```

Without `--force`, git rejects a push that is not a fast-forward, so `production` can only move
forward along `master`.

The workflow does not re-run CI: it deploys only a commit that is on `master`, where every commit
arrived through a PR whose required checks passed on a branch up to date with `master`. A dispatch
from another branch, or a push to `production` that is not on `master`, stops before Kamal runs.

You can also trigger it from the GitHub Actions tab with **Run workflow**, which takes an `action`
input:

| Action | Runs | When |
|---|---|---|
| `deploy` (default) | `kamal deploy` | Normal release |
| `setup` | `kamal setup` | First-time bootstrap on a new host |
| `redeploy` | `kamal redeploy` | Restart the current image without rebuilding |

Deploys are serialized (`concurrency: deploy`, no cancel-in-progress).

### Upgrading a fork to a new release

```bash
git remote add upstream https://github.com/rodacato/stockerly.git   # once
git fetch upstream --tags
git checkout master && git merge vX.Y.Z && git push origin master
```

Read the release's upgrade notes and take a backup first; then advance `production` as above. Migrations run
when the new container starts.

### Hotfix

There is no branch that goes straight to `production`. The fix lands on `master` through a PR like
any other change, then `master` is promoted with the command above. The guard would stop anything
else before Kamal runs.

## 7. Backups

The app does not back up its database. *Mi respaldo* in Settings is a copy to keep, not a restore: only the
trades go back in. Dump the database on a schedule and keep the file off the server:

```bash
ssh deploy@YOUR_HOST 'docker exec stockerly-postgres pg_dump -U stockerly -Fc stockerly_production' > new.dump \
  && mv new.dump "stockerly-$(date +%F).dump"
```

A run that fails leaves the earlier files alone.

To restore, follow *Starting over from an empty database*, and load the file after its second command, before
deploying:

```bash
ssh deploy@YOUR_HOST 'docker exec -i stockerly-postgres pg_restore -U stockerly --no-owner -d stockerly_production' < stockerly-YYYY-MM-DD.dump
```

The dump holds the provider keys and the two-factor secret encrypted. Keep the three `ACTIVE_RECORD_ENCRYPTION_*`
values somewhere else as well. Without them the provider keys have to be typed again, and two-factor stops
accepting codes until you clear it with
`bin/kamal app exec --reuse --roles web "bin/rails runner 'User.update_all(otp_secret: nil, otp_enrolled_at: nil)'"`. Rehearse a restore before you need one.

## 8. Useful Kamal Commands

All Kamal commands run from your **local machine** (not the VPS). Commands that *change* the
deployment need the same variables the first deploy needed — `.kamal/secrets` reads them straight
from your shell. Read-only commands do not; see [From the devcontainer](#from-the-devcontainer).

There is no `.env.production` in this repo: nothing creates it and `.gitignore` ignores `/.env*`, so
`source .env.production` fails. Either re-export the emergency block from step 4 in the shell you are working in,
or keep your own untracked file and source it:

```bash
set -a && source ~/.stockerly.production.env && set +a   # your own file, outside the repo
```

At minimum `HOST_IP`, `APP_HOST`, `POSTGRES_PASSWORD` and `SECRET_KEY_BASE` must be set, or the command
connects to the wrong place or boots a container with empty secrets.

Then:

```bash
bin/kamal details        # Check app status
bin/kamal logs           # Tail logs
bin/kamal console        # Open Rails console
bin/kamal shell          # Open bash shell
bin/kamal db             # Open psql on the postgres accessory
bin/kamal migrate        # Run pending migrations
bin/kamal rollback       # Rollback to previous version
bin/kamal app restart    # Restart the app
bin/kamal accessory restart postgres  # Restart PostgreSQL
```

The aliases are defined in `config/deploy.yml` under `aliases:` — that block is the authority if
this list ever drifts.

### Locked out: resetting a password without working mail

`/forgot-password` sends a link by email, which is exactly what is most likely to be unconfigured
on a fresh self-hosted box — so it is not the recovery path to rely on. Reset from the box instead:

```bash
bin/kamal shell
bin/rails "stockerly:reset_password[you@example.com]"
```

It prompts twice, echoes nothing, and refuses to run without a TTY rather than printing the
password into your scrollback. **Two-factor stays enrolled** — this replaces a password, not a
second factor; if you also lost your authenticator, use one of the recovery codes shown at
enrolment. The companion task is `stockerly:promote_admin[you@example.com]`.

This exists because a required third-party service — including your own mail — may not be there on
someone else's instance ([ADR-019](../architecture/adr/0019-self-contained-by-default.md), D55).

### From the devcontainer

See [.devcontainer/README.md](../../.devcontainer/README.md#deploy-tooling-from-the-container).

## Prometheus Metrics (optional)

The app can expose Prometheus metrics (Yabeda) for an external, self-hosted
Prometheus to scrape. The feature is **opt-in and decoupled from infrastructure** —
treat it like any third-party metrics endpoint: a standard HTTPS URL guarded by a
bearer token. No tunnel changes, no private port, no VPN required.

- **Enable it:** set the `METRICS_ENABLED` variable to `true` **and** add the `METRICS_TOKEN`
  secret. Either one missing leaves it off. The gate, the status codes and what is exposed are in
  `lib/middleware/metrics_endpoint.rb` and `config/initializers/yabeda.rb`.
- **Endpoint:** `GET https://<APP_HOST>/metrics` with `Authorization: Bearer <METRICS_TOKEN>`.
  No extra port, no tunnel change.

Example Prometheus scrape config:

```yaml
scrape_configs:
  - job_name: stockerly
    scheme: https
    metrics_path: /metrics
    authorization:
      type: Bearer
      credentials: "<METRICS_TOKEN>"
    static_configs:
      - targets: ["stockerly.example.com"]  # your APP_HOST
```

## Troubleshooting

**Site not loading after deploy:**
1. Check tunnel status: `systemctl status cloudflared`
2. Check kamal-proxy: `bin/kamal details`
3. Check app logs: `bin/kamal logs`

**502 Bad Gateway from Cloudflare:**
The app container probably isn't running or failed healthcheck. Check `bin/kamal logs`.

**Container fails healthcheck:**
Common causes: missing env vars, database not migrated. Check `bin/kamal logs`.

**Database connection refused:**
Verify PostgreSQL is running: `bin/kamal accessory details postgres`.

**Tunnel not connecting:**
```bash
ssh deploy@YOUR_SERVER_IP
systemctl status cloudflared
journalctl -u cloudflared -f
```

**A page returned a 500 and you want to know why:**
Turn on **Modo desarrollador** in Ajustes → Estado y mantenimiento, then open Ajustes → Errores
(`/admin/errors`). Every unhandled exception from a request or a job is recorded there with its
class, the failing application line, the full backtrace and the request that caused it, grouped so
a bug that fired forty times is one entry. How long they are kept is `ErrorEvent`'s concern (ADR-020).

The switch controls the screen, not the recording: errors are captured whether it is on or off, so
turning it on after the fact still shows what already happened.

**The error screen is empty but you know something failed:**
The tracker stores rows in PostgreSQL, so a failure that happens while the database is unreachable
cannot be recorded — by construction, not by oversight. For that class of failure the fallback is
the container log:
```bash
bin/kamal logs -f
bin/kamal accessory details postgres
```
