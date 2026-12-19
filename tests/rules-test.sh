#!/usr/bin/env bash
# Checks tests/rules.sh catches each kind of bad unit file. Runs on the host.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh

test_bad_fixtures_each_caught() {
  local out; out=$(bash tests/rules.sh tests/fixtures/bad 2>&1)
  local want
  for want in "no-health.container: health" "latest-tag.container: pinned" \
      "env-password.container: no-env-secret" "env-password-second.container: no-env-secret" "envfile.container: no-envfile" "published.container: ports"; do
    grep -qF "$want" <<<"$out" && ok "caught ${want%%.*}" || fail "caught ${want%%.*}" "missing '$want' in: $out"
  done
  bash tests/rules.sh tests/fixtures/bad >/dev/null 2>&1 && fail bad_exit "exit 0 for bad units" || ok bad_exit
}
test_good_dir_passes() {
  local out; out=$(bash tests/rules.sh quadlets 2>&1) && ok good_dir || fail good_dir "$out"
}
run_tests
