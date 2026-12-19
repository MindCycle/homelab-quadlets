#!/usr/bin/env bash
# Checks podman auto-update applies a good image and rolls back a bad one. Runs inside the harness.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
F=tests/fixtures/autoupdate
REG=127.0.0.1:5000
TAG=$REG/probe:stable
units=${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd

setup() {
  mkdir -p ~/.config/containers/registries.conf.d "$units"
  printf '[[registry]]\nlocation = "%s"\ninsecure = true\n' "$REG" > ~/.config/containers/registries.conf.d/probe.conf
  podman rm -f probe-registry >/dev/null 2>&1
  podman run -d --name probe-registry -p $REG:5000 \
    docker.io/library/registry@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373 >/dev/null
  wait_for 30 curl -fsS http://$REG/v2/
  push good v1
  install -m 0644 $F/probe.container "$units/"
  systemctl --user daemon-reload
  systemctl --user restart probe.service
}
push() { # push good|bad [VERSION]
  podman build -q --build-arg VERSION="${2:-x}" -t $TAG $F/$1 >/dev/null && podman push -q $TAG >/dev/null
}
served() { podman exec probe wget -qO- http://127.0.0.1:8080/ok 2>/dev/null; }
running_image() { podman inspect probe --format '{{.Image}}' 2>/dev/null; }

test_1_update_applies_good_image() {
  push good v2
  podman auto-update >/dev/null 2>&1
  [ "$(served)" = v2 ] && ok update_applies_good_image || fail update_applies_good_image "serving '$(served)'"
}
test_2_dry_run_reports_pending() {
  push good v3
  local out; out=$(podman auto-update --dry-run --format '{{.Unit}} {{.Updated}}' 2>&1)
  grep -q '^probe.service pending$' <<<"$out" && ok dry_run_reports_pending || fail dry_run_reports_pending "$out"
  podman auto-update >/dev/null 2>&1
}
test_3_bad_update_rolls_back() {
  local before; before=$(running_image)
  push bad
  local out; out=$(podman auto-update --format '{{.Unit}} {{.Updated}}' 2>&1)
  if grep -q '^probe.service rolled back$' <<<"$out" && [ "$(running_image)" = "$before" ] && [ "$(served)" = v3 ]; then
    ok bad_update_rolls_back
  else
    fail bad_update_rolls_back "output: $out; image changed: $([ "$(running_image)" = "$before" ] && echo no || echo yes); serving '$(served)'"
  fi
}
cleanup() {
  systemctl --user stop probe.service >/dev/null 2>&1
  rm -f "$units/probe.container" ~/.config/containers/registries.conf.d/probe.conf
  systemctl --user daemon-reload
  podman rm -f probe-registry >/dev/null 2>&1
}

if setup; then run_tests; rc=$?; else echo "FAIL setup"; rc=1; fi
cleanup
exit $rc
