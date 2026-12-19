#!/bin/sh
# Runs inside the pg-backup container. Writes a custom-format dump, checks it can be read,
# and only then gives it its final name. Keeps the newest 7 dumps.
set -eu
keep=7
ts=$(date -u +%Y%m%dT%H%M%SZ)
out=/backups/miniflux-$ts.dump
n=1; while [ -e "$out" ]; do out=/backups/miniflux-$ts-$n.dump; n=$((n + 1)); done
tmp=$out.tmp
trap 'rm -f "$tmp"' EXIT
pg_dump -Fc -h postgres -U miniflux miniflux > "$tmp"
[ -s "$tmp" ] || { echo "dump is empty" >&2; exit 1; }
# -f /dev/null makes pg_restore read every table's data, not just the table of contents.
pg_restore -f /dev/null "$tmp" || { echo "dump can't be read back" >&2; exit 1; }
mv "$tmp" "$out"
echo "wrote $(basename "$out") ($(wc -c < "$out") bytes)"
ls -1t /backups/miniflux-*.dump | tail -n +$((keep + 1)) | while read -r old; do rm -f "$old"; echo "removed $(basename "$old")"; done
