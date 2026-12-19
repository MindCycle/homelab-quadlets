#!/usr/bin/env bash
# Restores a dump from the backups volume into Postgres:  scripts/restore.sh <dump file name>
# Exit 2 if the file name is unsafe, the file is missing or empty, or pg_restore can't read it.
set -euo pipefail
name=${1:-}
if [[ ! "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.dump$ ]]; then
  echo "usage: $0 <file>.dump (a file name in the backups volume)" >&2; exit 2
fi
units=${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd
image=$(sed -n 's/^Image=//p' "$units/postgres.container")
pg() { podman run --rm --network lab -v backups:/backups:ro --secret pg-password,type=env,target=PGPASSWORD "$image" "$@"; }

# Read the whole dump first (-f /dev/null reads every table's data, not just the table of contents).
if ! pg sh -c '[ -s "/backups/$1" ] && pg_restore -f /dev/null "/backups/$1"' sh "$name" 2>/dev/null; then
  echo "refusing to restore $name: missing, empty or not a readable dump" >&2; exit 2
fi
echo "stopping Miniflux"
systemctl --user stop miniflux.service
trap 'systemctl --user start miniflux.service' EXIT
# One transaction: if anything fails, the database is left as it was.
pg pg_restore --clean --if-exists --no-owner --single-transaction --exit-on-error -h postgres -U miniflux -d miniflux "/backups/$name"
systemctl --user start miniflux.service
trap - EXIT
for _ in $(seq 60); do
  [ "$(curl -fsS --max-time 5 http://127.0.0.1:8080/healthcheck 2>/dev/null)" = OK ] && { echo "restored $name"; exit 0; }
  sleep 2
done
echo "Miniflux didn't come back healthy after the restore" >&2; exit 1
