# The real lab

This is the home lab the reference stack is drawn from. Names and addresses are left out;
counts and schedules are real (December 2026).

## The machine

One mini PC (24 threads, 96 GB RAM, an NVIDIA GPU for local models) running **Fedora Server 43**
and **Podman 5.8**. Everything runs **rootless**, as one normal user with *linger* turned on, so
the user's systemd instance starts at boot and the services come up with no one logged in.
Nothing runs as root except Podman's own plumbing.

## What runs on it

About **50 Quadlet `.container` units** (51 running services), plus 3 `.build` units for images
built from source on the machine:

| Area | Units | What |
|---|---|---|
| Own app | 16 | a personal-records web app, its workers, Postgres, a notification server, a mail catcher, a notes sync service |
| AI | 15 | an LLM gateway with its own Postgres and Redis, two model servers (CPU and GPU), a chat UI, a vector database, LLM tracing (6 containers) |
| Search | 2 | SearXNG and its Valkey cache |
| Photos and files | 9 | Immich (5) and Nextcloud (4) |
| Home | 1 | Home Assistant |
| Observability | 6 | Grafana, Loki, Alloy, VictoriaMetrics, vmalert, Pyroscope |

```mermaid
flowchart LR
  subgraph host["Fedora Server 43 · rootless Podman 5 · user with linger"]
    direction LR
    subgraph lab["network: homelab (shared bridge)"]
      app["own app + workers"] --> pg[(Postgres)]
      app --> gw["LLM gateway"] --> models["model servers"]
      app --> search["SearXNG"]
      obs["Grafana · Loki · Alloy · VictoriaMetrics"]
    end
    subgraph photos["network: immich"]
      immich["Immich"] --> ipg[(Postgres)]
    end
    subgraph files["network: nextcloud"]
      nc["Nextcloud"] --> ndb[(MariaDB)]
    end
    timers["systemd timers: backups · deploy · nightly tests · image cleanup"]
  end
  disk[("data SSD (bind mounts)")]
  host --- disk
  vpn(("private tailnet")) --> host
```

## How it fits together

- **Units.** Each service is a `.container` file in `~/.config/containers/systemd/`. systemd's
  Quadlet generator turns them into services at boot or on `systemctl --user daemon-reload`.
  Ordering uses normal systemd `Requires=`/`After=`.
- **Networks.** One shared bridge network (`homelab`) for most services, and their own
  networks for the two big third-party apps (Immich, Nextcloud), so their databases are only
  reachable by their own app containers. Containers find each other by container name.
- **Data.** State lives on a separate SSD as bind mounts (about 60 of them) with `:Z` SELinux
  labels, so the system disk can be rebuilt without touching data.
- **Access.** Web UIs are published on `127.0.0.1` and reached over a private tailnet, not
  exposed to the internet.
- **Health.** Health checks on the services that have a cheap probe; 17 of them use
  `HealthOnFailure=kill`, so a hung container is killed and restarted by systemd
  (`Restart=on-failure`) instead of sitting "running" but dead.
- **Timers** (systemd user timers):

  | When | What |
  |---|---|
  | every 15 min | build and deploy the own app if its branch has a new commit |
  | 02:00 | back up the lab's unit files and configuration |
  | 03:30 | back up the app database |
  | 03:30 | run the app's full test suite against the deployed image; notify on failure |
  | 04:30 | remove unused images |

## What the reference stack does differently

The lab grew service by service; the reference stack in this repo is what I'd start with today:

| Lab today | Reference stack |
|---|---|
| passwords in `EnvironmentFile=` files | Podman secrets, mounted as files where the app supports it |
| several images on `:latest` | images pinned by digest; one unit deliberately follows a tag with auto-update |
| `AutoUpdate=registry` set, but nothing runs `podman auto-update` ([incident 4](incidents.md#4-marked-for-auto-update-never-updated)) | auto-update tested end to end, including roll back |
| `.bak` copies of units next to live ones | units in git; history replaces the copies |
| restore never rehearsed | a restore test in CI on every push |
