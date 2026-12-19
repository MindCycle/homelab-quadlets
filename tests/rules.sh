#!/usr/bin/env bash
# Policy checks for Quadlet unit files: tests/rules.sh [DIR]  (default: quadlets)
# Prints "FILE: RULE" for each problem and exits 1 if there are any.
#   health        every .container has HealthCmd= (except oneshot jobs: pg-backup.container)
#   pinned        Image= is pinned by @sha256: unless the unit has AutoUpdate=registry
#   no-env-secret no Environment= variable named like a password, secret, key or token (KEY_FILE paths are fine)
#   no-envfile    no EnvironmentFile= (secrets come from Podman secrets)
#   ports         only caddy.container publishes ports, and only on 127.0.0.1
set -u
dir=${1:-quadlets}
problems=0
report() { echo "$1: $2"; problems=$((problems + 1)); }

for f in "$dir"/*.container; do
  [ -e "$f" ] || continue
  name=$(basename "$f")
  # Ignore comments; join nothing (Quadlet keys we check are single-line).
  body=$(grep -v '^[[:space:]]*[#;]' "$f")
  if [ "$name" != "pg-backup.container" ] && ! grep -q '^HealthCmd=' <<<"$body"; then
    report "$name" health
  fi
  if ! grep -q '^AutoUpdate=registry' <<<"$body" && ! grep -q '^Image=.*@sha256:[0-9a-f]\+' <<<"$body"; then
    report "$name" pinned
  fi
  # Check every KEY=value on each Environment= line; KEY_FILE (a path to a secret) is fine.
  if grep '^Environment=' <<<"$body" | sed 's/^Environment=//' | tr ' ' '\n' | tr -d '"' | cut -s -d= -f1 \
      | grep -Ei '(PASS|SECRET|KEY|TOKEN)' | grep -viq '_FILE$'; then
    report "$name" no-env-secret
  fi
  if grep -q '^EnvironmentFile=' <<<"$body"; then
    report "$name" no-envfile
  fi
  if grep -q '^PublishPort=' <<<"$body"; then
    if [ "$name" != "caddy.container" ] || grep '^PublishPort=' <<<"$body" | grep -vq '^PublishPort=127\.0\.0\.1:'; then
      report "$name" ports
    fi
  fi
done
exit $((problems > 0))
