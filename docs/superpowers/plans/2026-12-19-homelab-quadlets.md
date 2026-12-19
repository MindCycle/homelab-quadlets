# homelab-quadlets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A public repo with a rootless Podman Quadlet reference stack that CI really starts, backs up, restores and rolls back, plus a write-up of the owner's real home lab.

**Architecture:** Quadlet unit files in `quadlets/` are installed into a normal user's `~/.config/containers/systemd`. Tests are POSIX shell scripts run inside a Fedora 43 container with systemd as PID 1 and a lingering user `lab`, so CI gets the same Podman 5 and rootless systemd user session as the real lab. The same harness runs locally in Docker and on GitHub's ubuntu runner.

**Tech Stack:** Podman 5 Quadlets, systemd user units, Caddy, Miniflux, Postgres 18, SearXNG, bash, Docker (harness host only), GitHub Actions.

**Spec:** `docs/design.md`

## Global Constraints

- Commit as MindCycle `64628617+MindCycle@users.noreply.github.com`; MIT licence, holder "MindCycle"; every Action pinned by full SHA with a version comment; `permissions: contents: read`.
- No cost: GitHub-hosted runner only.
- Nothing in the repo or history may contain a real hostname, Tailscale name/address, LAN address, username path, email, phone or password. Example names only: host `lab-host`, user `lab`, domain `lab.example`, addresses from 192.0.2.0/24 (RFC 5737).
- The reference stack is written fresh; no unit from the lab host is copied.
- Only Caddy publishes a port (`8080` on 127.0.0.1); everything else stays on the internal `lab` network.
- Passwords only via Podman secrets (`Secret=`); no `EnvironmentFile=` and no `Environment=` holding a password, secret or key.
- Images pinned by `@sha256:` digest, except a unit with `AutoUpdate=registry`, which needs a tag (see Ruling R1).
- Every container has `HealthCmd=`.
- A green CI must mean the stack was actually started (anti-goal in the spec).

**Ruling R1 (spec conflict: "pinned by digest" vs "auto-update with rollback"):** Postgres, Miniflux and Caddy are pinned by digest (updated by a reviewed digest bump). SearXNG uses a tag with `AutoUpdate=registry` and `Notify=healthy`, so a bad update rolls back. The rollback itself is proven by a test unit served from a local registry (Task 5), since a real upstream image can't be made to fail on demand. The README explains the trade-off.

**Ruling R2 (CI Podman):** CI runs inside a Fedora 43 systemd container (Podman 5), not on the runner's own Podman, because `Notify=healthy` (needed for rollback) is a Podman 5 feature. Fallback if Task 1 proves this impossible on GitHub's runner: run on the runner's Podman, drop `Notify=healthy`, and say so in the README.

## Review Focus

1. Running `install.sh` twice must not create new secrets (a new Postgres password would lock the app out of its own database) — Task 3 test `install_twice_keeps_secrets`.
2. A backup taken while Postgres is down must fail the unit visibly, not leave an empty file — Task 4 test `backup_fails_when_db_down`.
3. A truncated or zero-byte dump must never replace a good one, and restore must refuse it — Task 4 test `restore_refuses_empty_dump`.
4. After a reboot the stack must come back with no one logged in (linger, units enabled) — Task 3 test `starts_without_login`.
5. When an upstream app is down, Caddy must answer 502 quickly, not hang — Task 3 test `proxy_502_when_app_down`.

---

## File Structure

```
ci/Containerfile            Fedora 43 + systemd + podman + user lab (linger)
ci/harness.sh               build | up | exec <cmd> | down   (Docker on the host)
quadlets/lab.network
quadlets/postgres.container  quadlets/postgres-data.volume
quadlets/miniflux.container
quadlets/searxng.container   quadlets/searxng-cache.volume
quadlets/caddy.container
quadlets/pg-backup.container quadlets/pg-backup.timer  quadlets/backups.volume
config/Caddyfile
config/searxng/settings.yml
scripts/make-secrets.sh     create missing secrets only
scripts/install.sh          copy units + config, make secrets, daemon-reload, start
scripts/restore.sh <dump>   restore a dump into postgres
tests/lib.sh                assert helpers (ok, fail, wait_for)
tests/rules.sh              policy checks on quadlets/ (and fixtures)
tests/fixtures/bad/*.container
tests/lint.sh               quadlet dry run + systemd-analyze verify
tests/smoke.sh  tests/backup-restore.sh  tests/rollback.sh
tests/fixtures/autoupdate/probe.container  tests/fixtures/autoupdate/{good,bad}/Containerfile
tests/no-leaks.sh           generic leak patterns (ts.net, RFC1918, /home/<name>, emails)
tests/run-all.sh            runs every test inside the harness, prints timings
.github/workflows/ci.yml  .github/dependabot.yml
README.md  docs/lab.md  docs/incidents.md  LICENSE  SECURITY.md
```

Test convention: each test script defines functions named `test_*`, sources `tests/lib.sh`, runs each, prints `ok <name>` / `FAIL <name>: <reason>`, exits non-zero on any failure.

---

### Task 1: Harness — rootless systemd user session in a container

**Files:** Create `ci/Containerfile`, `ci/harness.sh`, `tests/lib.sh`, `tests/harness.sh` (test), `.gitignore`

**Interfaces:**
- Produces: `ci/harness.sh build|up|exec "<cmd>"|down`. `exec` runs `<cmd>` as user `lab` in a login-like environment (`XDG_RUNTIME_DIR=/run/user/1000`, `DBUS_SESSION_BUS_ADDRESS` set) with the repo mounted read-only at `/src`. Container name `hq-harness`.
- Produces: `tests/lib.sh` with `ok NAME`, `fail NAME REASON`, `wait_for SECONDS CMD...` (retries every 2 s), `run_tests` (runs every `test_*` function, exit code = failures).

- [ ] **Step 1: Write the failing test** `tests/harness.sh` (runs on the host):
  - `test_rootless`: `ci/harness.sh exec 'podman info --format {{.Host.Security.Rootless}}'` prints `true`
  - `test_user_systemd`: `ci/harness.sh exec 'systemctl --user is-system-running'` prints `running` or `degraded`
  - `test_linger`: `ci/harness.sh exec 'loginctl show-user lab -p Linger'` prints `Linger=yes`
  - `test_quadlet_generator`: `ci/harness.sh exec 'test -x /usr/lib/systemd/user-generators/podman-user-generator'`
- [ ] **Step 2: Run** `bash tests/harness.sh` — Expected: FAIL (harness missing).
- [ ] **Step 3: Implement.** `Containerfile`: `FROM registry.fedoraproject.org/fedora:43` pinned by digest; `dnf install podman systemd passt fuse-overlayfs procps-ng curl jq`; `useradd -u 1000 lab`; subuid/subgid ranges; enable linger by creating `/var/lib/systemd/linger/lab`; `CMD ["/sbin/init"]`. `harness.sh up`: `docker run -d --name hq-harness --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup:rw -v "$PWD":/src:ro --tmpfs /run --tmpfs /tmp hq-harness`, then wait until `systemctl is-system-running` is `running|degraded`. `exec`: `docker exec -u lab -e XDG_RUNTIME_DIR=/run/user/1000 -e DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus -w /src hq-harness bash -lc "$*"`.
- [ ] **Step 4: Run** `ci/harness.sh build && ci/harness.sh up && bash tests/harness.sh` locally (Docker Desktop) — Expected: 4 ok. If rootless Podman can't run here, record the error and apply Ruling R2's fallback before going on.
- [ ] **Step 5: Commit** `feat: Fedora 43 systemd harness with a rootless user session`.

### Task 2: Policy rules and lint

**Files:** Create `tests/rules.sh`, `tests/fixtures/bad/{no-health,latest-tag,env-password,envfile,published}.container`, `tests/lint.sh`

**Interfaces:**
- Produces: `tests/rules.sh [DIR]` (default `quadlets/`), prints one line per violation `FILE: RULE`, exit 1 if any. Rules: `health` (every `.container` has `HealthCmd=`, except `pg-backup.container`, a oneshot), `pinned` (`Image=` contains `@sha256:` unless the file has `AutoUpdate=registry`), `no-env-secret` (no `Environment=` line whose key matches `PASS|SECRET|KEY|TOKEN`), `no-envfile` (no `EnvironmentFile=`), `ports` (only `caddy.container` has `PublishPort=`, and it starts with `127.0.0.1:`).
- Produces: `tests/lint.sh` (runs in harness): `/usr/libexec/podman/quadlet -dryrun -user` on a copy of `quadlets/` with exit 0 and no `converting` errors, then `systemd-analyze --user verify` on the generated units.

- [ ] **Step 1: Write the failing test** `tests/rules-test.sh`: `test_bad_fixtures_each_caught` — for each fixture, `tests/rules.sh tests/fixtures/bad` output contains `no-health.container: health`, `latest-tag.container: pinned`, `env-password.container: no-env-secret`, `envfile.container: no-envfile`, `published.container: ports`; `test_good_dir_passes` — `tests/rules.sh quadlets` exits 0 (create `quadlets/` with only `lab.network` for now).
- [ ] **Step 2: Run** — Expected: FAIL (rules.sh missing).
- [ ] **Step 3: Implement** `rules.sh` (grep/awk) and `lint.sh`.
- [ ] **Step 4: Run** `bash tests/rules-test.sh` → 2 ok; `ci/harness.sh exec 'bash tests/lint.sh'` → exit 0.
- [ ] **Step 5: Commit** `test: Quadlet policy rules and lint`.

### Task 3: The stack — network, Postgres, Miniflux, SearXNG, Caddy, secrets, install

**Files:** Create the quadlets listed under File Structure (except backup ones), `config/Caddyfile`, `config/searxng/settings.yml`, `scripts/make-secrets.sh`, `scripts/install.sh`, `tests/smoke.sh`

**Interfaces:**
- Produces: secrets `pg-password`, `miniflux-db-url`, `miniflux-admin-password`, `searxng-secret` (32 random bytes, base64; `miniflux-db-url` built from `pg-password`). `make-secrets.sh` skips any that exist.
- Produces: `install.sh` copies `quadlets/*` to `~/.config/containers/systemd/`, `config/*` to `~/.config/homelab-quadlets/`, runs `make-secrets.sh`, `systemctl --user daemon-reload`, `systemctl --user start caddy.service` (which `Requires=` the apps).
- Produces: Caddy routes `http://127.0.0.1:8080/` → Miniflux (`BASE_URL=http://127.0.0.1:8080/`), `/search/*` → SearXNG; container names `postgres`, `miniflux`, `searxng`, `caddy`.
- Miniflux reads `DATABASE_URL_FILE` and `ADMIN_PASSWORD_FILE` from secrets mounted as files (`Secret=name,type=mount,target=/run/secrets/name`); Postgres reads `POSTGRES_PASSWORD_FILE`. Check Miniflux's docs at the pinned version for the `_FILE` variants; if absent, use `type=env` and confirm the value is not shown by `podman inspect` (test below).

- [ ] **Step 1: Write the failing test** `tests/smoke.sh` (runs in harness after `install.sh`):
  - `test_miniflux_healthy`: `curl -fsS http://127.0.0.1:8080/healthcheck` = `OK` (wait_for 180)
  - `test_search_healthy`: `curl -fsS http://127.0.0.1:8080/search/healthz` = `OK`
  - `test_all_healthy`: `podman ps --format '{{.Names}} {{.Status}}'` shows `(healthy)` for all four
  - `test_only_proxy_published`: `podman ps --format '{{.Names}} {{.Ports}}'` has ports only for `caddy`, bound to `127.0.0.1:8080`
  - `test_password_not_in_inspect`: the value of `pg-password` (read via `podman secret inspect --showsecret`) does not appear in `podman inspect postgres miniflux`
  - `install_twice_keeps_secrets`: secret IDs before and after a second `install.sh` are identical, and Miniflux is still healthy
  - `starts_without_login`: `systemctl --user is-enabled` ⇒ generated units report `generated`, and `default.target.wants` contains `caddy.service`; after `systemctl --user stop caddy miniflux searxng postgres` and `systemctl --user start default.target`, Miniflux is healthy again
  - `proxy_502_when_app_down`: stop `miniflux.service`; `curl -s -o /dev/null -w '%{http_code}' --max-time 10 http://127.0.0.1:8080/` = `502`; start it again
- [ ] **Step 2: Run** `ci/harness.sh exec 'bash tests/smoke.sh'` — Expected: FAIL (nothing installed).
- [ ] **Step 3: Implement** the units, configs and scripts. Pin `docker.io/library/postgres:18-alpine`, `docker.io/miniflux/miniflux:<current 2.x>`, `docker.io/library/caddy:<current 2.x>-alpine` by digest (look up with `podman manifest inspect` / `skopeo inspect`, record tag in a comment). SearXNG: `docker.io/searxng/searxng:latest`, `AutoUpdate=registry`, `Notify=healthy`. Health checks: `pg_isready`, Miniflux `/usr/bin/miniflux -healthcheck auto`, SearXNG `wget -qO- http://127.0.0.1:8080/healthz`, Caddy `wget -qO- http://127.0.0.1:8080/healthz` (Caddy `respond /healthz 200`). Each `[Install] WantedBy=default.target`.
- [ ] **Step 4: Run** `ci/harness.sh exec 'bash scripts/install.sh && bash tests/smoke.sh'` → 8 ok; `bash tests/rules.sh` → exit 0; `ci/harness.sh exec 'bash tests/lint.sh'` → exit 0.
- [ ] **Step 5: Commit** `feat: reference stack with secrets, health checks and one published port`.

### Task 4: Backups and restore

**Files:** Create `quadlets/pg-backup.container`, `quadlets/pg-backup.timer`, `quadlets/backups.volume`, `scripts/restore.sh`, `tests/backup-restore.sh`

**Interfaces:**
- Produces: `pg-backup.service` (oneshot, postgres image, `pg_dump -Fc -h postgres -U postgres miniflux` to `/backups/miniflux-<UTC yyyymmddTHHMMSSZ>.dump.tmp`, checks size > 0 and `pg_restore -l` succeeds, then renames to `.dump`; deletes all but the newest 7 `.dump` files). Timer `OnCalendar=*-*-* 03:15:00`, `Persistent=true`, `RandomizedDelaySec=10m`.
- Produces: `scripts/restore.sh <dump file name in the backups volume>`: refuses a missing/empty file or one `pg_restore -l` rejects (exit 2, message), else stops Miniflux, restores with `pg_restore --clean --if-exists`, starts Miniflux, waits for healthy.

- [ ] **Step 1: Write the failing test** `tests/backup-restore.sh`:
  - `test_round_trip`: create user `restore-check` via `POST /v1/users` (admin basic auth, admin password from the secret); `systemctl --user start pg-backup.service`; delete the user via API; `scripts/restore.sh <newest dump>`; `GET /v1/users` lists `restore-check`
  - `test_retention`: run the backup 9 times; exactly 7 `.dump` files remain and no `.tmp`
  - `backup_fails_when_db_down`: stop `postgres.service`; `systemctl --user start pg-backup.service` exits non-zero; no new `.dump` and no `.tmp` left; start postgres
  - `restore_refuses_empty_dump`: create a zero-byte `bad.dump` in the volume; `scripts/restore.sh bad.dump` exits 2 and Miniflux data is unchanged
  - `test_timer_scheduled`: `systemctl --user list-timers pg-backup.timer` shows a next run
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `ci/harness.sh exec 'bash scripts/install.sh && bash tests/backup-restore.sh'` → 5 ok; rules and lint still pass.
- [ ] **Step 5: Commit** `feat: nightly pg_dump with retention and a checked restore`.

### Task 5: Auto-update with rollback

**Files:** Create `tests/fixtures/autoupdate/probe.container`, `tests/fixtures/autoupdate/good/Containerfile`, `tests/fixtures/autoupdate/bad/Containerfile`, `tests/rollback.sh`

**Interfaces:**
- Consumes: harness `exec`.
- Produces: `tests/rollback.sh` runs a local registry (`docker.io/library/registry:2` by digest, `127.0.0.1:5000`, `--tls-verify=false` via `registries.conf.d` drop-in in the user's config), builds `good` (busybox httpd serving `/ok`) and `bad` (health check always fails) from a digest-pinned busybox, pushes them as `127.0.0.1:5000/probe:stable`.

- [ ] **Step 1: Write the failing test** `tests/rollback.sh`:
  - `test_update_applies_good_image`: push good v1, start probe; push good v2 (different label); `podman auto-update` → probe runs v2 and is healthy
  - `test_bad_update_rolls_back`: push bad; `podman auto-update` output shows `rolled back` (or `UPDATED` false with rollback) and probe runs the previous image ID and is healthy
  - `test_dry_run_reports_pending`: after pushing a new image, `podman auto-update --dry-run --format '{{.Updated}}'` prints `pending`
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement** the fixtures and script; probe unit has `AutoUpdate=registry`, `Notify=healthy`, `HealthCmd=wget -qO- http://127.0.0.1:8080/ok`, `HealthStartPeriod=5s`, `HealthRetries=2`.
- [ ] **Step 4: Run** → 3 ok.
- [ ] **Step 5: Commit** `test: auto-update applies good images and rolls back bad ones`.

### Task 6: CI

**Files:** Create `tests/run-all.sh`, `.github/workflows/ci.yml`, `.github/dependabot.yml`

**Interfaces:**
- Produces: `tests/run-all.sh` (host): harness build+up, then in harness `lint.sh`, `install.sh`, `smoke.sh`, `backup-restore.sh`, `rollback.sh`; prints each with seconds; always runs `harness.sh down`; exit = failures. Rules and leak scan run on the host first.
- ci.yml: on push to main, PRs, workflow_dispatch; one job on `ubuntu-24.04`, `timeout-minutes: 30`, checkout (persist-credentials false) then `bash tests/run-all.sh`; on failure upload `journalctl --user` and `podman ps -a` output as an artifact (from the harness). A green run requires all suites, so the anti-goal is covered.

- [ ] **Step 1:** Run `bash tests/run-all.sh` locally — Expected: all suites ok (this is the regression gate for Tasks 1–5 together).
- [ ] **Step 2:** Write `ci.yml` and `dependabot.yml` (github-actions, docker in `/ci`, weekly); `docker run --rm -v "$PWD":/repo -w /repo rhysd/actionlint:latest` → no output.
- [ ] **Step 3: Commit** `ci: run every suite in the harness on GitHub's runner`.

### Task 7: Write-up and repo docs

**Files:** Create `README.md`, `docs/lab.md`, `docs/incidents.md`, `LICENSE`, `SECURITY.md`, `tests/no-leaks.sh`

**Interfaces:**
- `tests/no-leaks.sh`: fails on `\.ts\.net`, RFC 1918 addresses (`10.`, `172.16–31.`, `192.168.`), home folders other than lab's, macOS and Windows user folders, email addresses other than `noreply` ones. Run on host by `run-all.sh`.
- A private word list (owner's names, real hostnames, usernames) lives **outside** the repo (scratchpad) and is grepped against the whole history before publishing; it is never committed.

- [ ] **Step 1: Write the failing test:** plant a file with a fake tailnet host name and a fake home folder other than lab's; `bash tests/no-leaks.sh` must fail naming both; delete the file.
- [ ] **Step 2: Implement** `no-leaks.sh`; run → exit 0 on the clean tree.
- [ ] **Step 3: Write `docs/lab.md`** from the real lab (facts gathered read-only from the lab host): Fedora Server, rootless Podman 5, ~60 units grouped by area (apps, AI, photos/files, observability), one shared bridge network + per-app networks, data on a separate SSD, ports on 127.0.0.1 behind a tailnet, systemd timers (backup, nightly check, auto-update, image cleanup). Mermaid diagram. Every name generic.
- [ ] **Step 4: Write `docs/incidents.md`** — 3–4 stories, each: what happened, how it was found, the fix, what changed. Candidates: rootless network namespace without a default route after a Wi-Fi/ethernet change; a search container that must be restarted through systemd, not `podman restart`, or its unit state drifts; a build that ran out of memory until the build heap was raised; a local model whose context window was too small for its callers. Check each against memory/notes; no names, addresses or dates more precise than the month.
- [ ] **Step 5: Write README** (what, why, quick start, what CI proves, Ruling R1 trade-off, results with real CI timings), `LICENSE` (MIT 2026 MindCycle), `SECURITY.md`.
- [ ] **Step 6:** `bash tests/run-all.sh` → all ok; private word-list grep over `git log -p --all` → 0 hits.
- [ ] **Step 7: Commit** `docs: home-lab write-up, incidents and README`.

### Task 8: Publish

- [ ] **Step 1:** Final leak scan (generic + private list over full history); authors all MindCycle noreply.
- [ ] **Step 2:** `gh repo create MindCycle/homelab-quadlets --public --source . --push`; description, topics (podman, quadlet, systemd, homelab, rootless, self-hosted), private vulnerability reporting on.
- [ ] **Step 3:** Watch the first CI run; fix until green; put real timings in README.
- [ ] **Step 4:** Offer resume line + hub pieces to the owner (same pattern as the other portfolio repos).
