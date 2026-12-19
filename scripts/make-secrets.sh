#!/usr/bin/env bash
# Creates the stack's Podman secrets. A secret that already exists is left alone, so running
# this again never changes a password the database already uses.
set -euo pipefail
random() { tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32; }
make() { # make NAME VALUE
  if podman secret exists "$1"; then echo "secret $1: kept"; return; fi
  printf '%s' "$2" | podman secret create "$1" - >/dev/null
  echo "secret $1: created"
}
make pg-password "$(random)"
pg=$(podman secret inspect --showsecret --format '{{.SecretData}}' pg-password)
make miniflux-db-url "postgres://miniflux:${pg}@postgres/miniflux?sslmode=disable"
make miniflux-admin-password "$(random)"
make searxng-secret "$(random)"
