#!/usr/bin/env bash
# Checks tests/no-leaks.sh catches planted leaks. Runs on the host.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
test_catches_planted_leaks() {
  local f=leak-probe.txt out
  printf 'host.tail0000.ts.net\nlisten 192.168.1.20\nsee /home/alice/notes\nmail bob@example.org\nvpn 100.101.102.103\nv6 fd7a:115c:a1e0::1\n' > $f
  out=$(bash tests/no-leaks.sh 2>&1); local rc=$?
  rm -f $f
  local want
  for want in ts.net 192.168.1.20 /home/alice bob@example.org 100.101.102.103 fd7a:115c:a1e0; do
    grep -qF "$want" <<<"$out" && ok "catches $want" || fail "catches $want" "$out"
  done
  [ $rc -ne 0 ] && ok leaks_fail_exit || fail leaks_fail_exit "exit 0"
}
test_clean_tree_passes() {
  local out; out=$(bash tests/no-leaks.sh 2>&1) && ok clean_tree || fail clean_tree "$out"
}
run_tests
