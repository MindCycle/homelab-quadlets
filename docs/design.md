# homelab-quadlets — short design

Date: 2026-12-19. Status: approved by the owner ("Yes").

## Why
A public portfolio project showing Linux and container operations: systemd, rootless Podman,
networking, secrets, backups and updates. The owner runs a real home lab on rootless Podman
Quadlets (about 50 units); the other four portfolio repos don't cover this.

## Goals
1. **Write-up of the real lab** (docs/): a diagram, how units, networks, volumes, timers and
   updates fit together, and 3–4 short incident stories with what was learned (e.g. the rootless
   network with no default route, health checks that kill a stuck container, auto-update choices).
2. **Reference stack anyone can run** (quadlets/): Caddy reverse proxy, Miniflux (web app),
   Postgres and SearXNG as rootless Quadlets with:
   - Podman secrets, not env files with passwords
   - images pinned by digest
   - health checks on every container
   - a backup timer (pg_dump) and a restore test that checks the data comes back
   - auto-update with rollback when the new image fails its health check
   - one internal network; only the proxy publishes a port
3. **CI on GitHub's runner**: lint the unit files, generate the systemd units, start the stack as a
   normal user, run a backup and a restore, check the app still answers. Badge and timings in README.

## Non-goals
- Not a copy of the lab host: the reference stack is written fresh; the lab host is the source of the
  write-up's facts and lessons only.
- No Kubernetes, no Ansible, no cloud.
- Changing the lab host itself is a separate, optional follow-up, each change approved by the owner.

## Anti-goals (failure even if it works)
- Any real hostname, Tailscale name or address, LAN address, username path, email, phone or
  password in the repo or its history.
- A CI badge that is green without actually starting the stack.

## Constraints
- Commit as MindCycle (noreply email); MIT licence, holder "MindCycle"; Actions pinned by SHA.
- No cost: GitHub-hosted runner only.
- The runner's Podman may be older than the lab host's 5.8; the stack uses only Quadlet keys the CI
  Podman supports, or CI installs a newer Podman. The plan verifies which.

## Approaches
- **A. Write-up only** — quickest, but nothing runnable or tested; weak evidence.
- **B. Write-up + runnable reference stack with CI** — chosen: shows the practices working and
  tested, without exposing the real lab.
- **C. Publish sanitised copies of the real units** — most authentic, but high risk of leaking
  details and shows the weak spots (env-file passwords, :latest images).

## Left to the builder
Exact images and digests, Caddy config, how CI gets a working rootless systemd user session,
script language for backup/restore checks (shell preferred), diagram format (Mermaid in Markdown).
