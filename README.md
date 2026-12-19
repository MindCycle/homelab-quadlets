# homelab-quadlets

[![ci](https://github.com/MindCycle/homelab-quadlets/actions/workflows/ci.yml/badge.svg)](https://github.com/MindCycle/homelab-quadlets/actions/workflows/ci.yml)

A small self-hosted stack run the way I run my home lab: **rootless Podman Quadlets** managed by
**systemd**, with secrets, health checks, nightly backups, a rehearsed restore and auto-update that
rolls back a bad image. CI doesn't just lint the files: it **starts the whole stack** as a normal
user in a Fedora test machine, backs it up, deletes data, restores it and pushes a broken update.

- **[docs/lab.md](docs/lab.md)** — the real lab this is drawn from: about 50 containers on one
  mini PC, how units, networks, data and timers fit together.
- **[docs/incidents.md](docs/incidents.md)** — four things that went wrong and what changed.

## The stack

```mermaid
flowchart LR
  you(("browser")) -->|127.0.0.1:8080| caddy["Caddy<br/>(only published port)"]
  subgraph net["network: lab (internal names)"]
    caddy -->|/| miniflux["Miniflux"] --> pg[(Postgres)]
    caddy -->|/search/| searxng["SearXNG<br/>(auto-updates)"]
    backup["pg-backup<br/>(timer, 03:15)"] --> pg
  end
  backup --> vol[("backups volume<br/>newest 7 kept")]
```

| Practice | How |
|---|---|
| Rootless, starts at boot | units in `~/.config/containers/systemd/`, user with linger, `WantedBy=default.target` |
| No passwords in files | four Podman secrets made by `scripts/make-secrets.sh`; mounted as files (`*_FILE`) or, for SearXNG, as an env var Podman doesn't show in `podman inspect` |
| Reproducible images | Postgres, Miniflux and Caddy pinned by `@sha256:` digest |
| Health and start order | `HealthCmd=` on every service; `Notify=healthy` so dependants start only once a service is healthy |
| One way in | only Caddy publishes a port, on `127.0.0.1`; Postgres is reachable only on the internal network |
| Backups | `pg-backup.timer` runs a oneshot container: `pg_dump`, check it reads back, then rename; keep 7 |
| Restore | `scripts/restore.sh <file>` reads the whole dump first and refuses unsafe names, empty or cut-off dumps; then restores in one transaction, so a failure leaves the database as it was |
| Updates | `podman-auto-update.timer` runs daily; SearXNG follows its tag with `AutoUpdate=registry`; `HealthOnFailure=kill` + `Notify=healthy` make a bad image fail fast so `podman auto-update` rolls back |

**Pinned or auto-updated?** A unit can't do both: auto-update needs a tag to follow, a digest
never changes. Stateful or user-facing services are pinned and updated by a reviewed digest bump.
SearXNG, which holds no data and is easy to replace, follows its tag and rolls back on failure.
This is the split I'd use in the lab too ([incident 4](docs/incidents.md#4-marked-for-auto-update-never-updated)).

## Quick start

On a Linux machine with Podman 5 and systemd (tested on Fedora 43), as a normal user:

```sh
loginctl enable-linger "$USER"   # start your services at boot without logging in
bash scripts/install.sh          # copies units and config, creates secrets, starts the stack
xdg-open http://127.0.0.1:8080/  # Miniflux; user "admin"
podman secret inspect --showsecret --format '{{.SecretData}}' miniflux-admin-password
```

Running `install.sh` again is safe: existing secrets are kept, so the database password never
changes under the app.

## What CI proves

`tests/run-all.sh` runs everything, locally (Docker) or on GitHub's runner:

| Suite | Checks |
|---|---|
| leak scan | no tailnet names or addresses, private addresses, home folders or email addresses in the repo |
| policy rules | every unit has a health check, a pinned image (unless auto-updating), no password variable in `Environment=`, no `EnvironmentFile=`, only Caddy publishes a port and only on 127.0.0.1; each rule is tested against a bad unit |
| test machine | Fedora 43 with systemd as PID 1, rootless Podman, a lingering user session |
| lint | Quadlet's generator converts every unit and `systemd-analyze verify` accepts them; a unit with a typo is rejected |
| smoke | all four services healthy; only Caddy published; the password isn't in `podman inspect`; a second install keeps the secrets; the stack comes back via `default.target`; the auto-update timer is scheduled; Caddy answers 502 within seconds when Miniflux is down |
| backup and restore | a user created, backed up, deleted and restored; 9 backups leave 7; a backup with Postgres down fails and writes nothing; empty dumps, dumps cut off halfway and unsafe names are refused, leaving the data unchanged |
| auto-update and roll back | with a local registry: a good image is applied, `--dry-run` reports `pending`, a bad image is rolled back. The test fails if `HealthOnFailure=kill` and `Notify=healthy` are removed |

All 43 checks pass from a fresh test machine in about 4 minutes, both on GitHub's runner and
locally (Docker Desktop on Windows, WSL2). First CI run, `ubuntu-24.04`:

| Suite | Time |
|---|---|
| leak scan, policy rules, lint | under 1 s each |
| test machine (build and boot) | 31 s |
| install (pull images, start, healthy) | 48 s |
| smoke | 50 s |
| backup and restore | 41 s |
| auto-update and roll back | 57 s |
| **whole run** | **227 s** (job 4 min) |

**One difference from a real host:** the test machine sets netavark's firewall driver to
iptables, because its nftables rules fail inside a rootless user namespace on the WSL2 kernel.
The stack doesn't depend on the driver.

## Layout

```
quadlets/   unit files: lab.network, postgres, miniflux, searxng, caddy, pg-backup (+ volumes)
systemd/    pg-backup.timer (Quadlet doesn't handle timers; installed as a normal user unit)
config/     Caddyfile, SearXNG settings, the backup script
scripts/    install.sh, make-secrets.sh, restore.sh
tests/      the suites above; tests/fixtures/ has bad units and the auto-update probe
ci/         the Fedora 43 test machine and harness.sh
```

## Licence

MIT. See [LICENSE](LICENSE).
