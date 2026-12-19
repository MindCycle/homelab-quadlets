#!/usr/bin/env bash
# Checks the harness gives a rootless Podman and a systemd user session. Runs on the host.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
H=ci/harness.sh

test_rootless() {
  local out; out=$(bash $H exec 'podman info --format {{.Host.Security.Rootless}}' 2>&1)
  [ "$out" = "true" ] && ok rootless || fail rootless "$out"
}
test_user_systemd() {
  local out; out=$(bash $H exec 'systemctl --user is-system-running' 2>&1)
  case "$out" in running|degraded) ok user_systemd ;; *) fail user_systemd "$out" ;; esac
}
test_linger() {
  local out; out=$(bash $H exec 'loginctl show-user lab -p Linger' 2>&1)
  [ "$out" = "Linger=yes" ] && ok linger || fail linger "$out"
}
test_quadlet_generator() {
  bash $H exec 'test -x /usr/lib/systemd/user-generators/podman-user-generator' && ok quadlet_generator || fail quadlet_generator "generator missing"
}
test_runs_container() {
  local out; out=$(bash $H exec 'podman run --rm docker.io/library/busybox:1.37 echo hi' 2>&1 | tail -1)
  [ "$out" = "hi" ] && ok runs_container || fail runs_container "$out"
}
run_tests
