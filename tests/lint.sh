#!/usr/bin/env bash
# Generates systemd units from Quadlet files the way systemd does at boot, then has systemd
# check them. Runs inside the harness: tests/lint.sh [DIR]  (default: quadlets)
set -euo pipefail
src=${1:-quadlets}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/in" "$work/out"
cp "$src"/* "$work/in/"
# Quadlet exits non-zero and names the file and key when a unit can't be converted.
if ! out=$(QUADLET_UNIT_DIRS="$work/in" /usr/libexec/podman/quadlet -user -no-kmsg-log "$work/out" 2>&1); then
  echo "$out"; exit 1
fi
if grep -i 'unsupported\|error\|converting' <<<"$out"; then exit 1; fi
units=("$work"/out/*.service)
[ -e "${units[0]}" ] || { echo "no units generated"; exit 1; }
# Units are checked together so Requires=/After= between them resolve.
SYSTEMD_UNIT_PATH="$work/out:" systemd-analyze --user verify "${units[@]}"
echo "lint ok: ${#units[@]} units"
