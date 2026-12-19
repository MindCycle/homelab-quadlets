#!/usr/bin/env bash
# Runs every check from a fresh test machine and prints how long each took.
# Exit code = number of suites that failed. Logs of a failed run go to ci-logs/.
set -u
cd "$(dirname "$0")/.."
H=ci/harness.sh
failed=0
step() { # step NAME COMMAND...
  local name=$1 start=$SECONDS; shift
  printf '\n== %s\n' "$name"
  if "$@"; then printf -- '-- %s: ok (%ss)\n' "$name" $((SECONDS - start))
  else printf -- '-- %s: FAILED (%ss)\n' "$name" $((SECONDS - start)); failed=$((failed + 1)); fi
}
in_harness() { bash $H exec "$1"; }

trap 'bash $H down' EXIT
step "leak scan" bash -c 'bash tests/no-leaks-test.sh && bash tests/no-leaks.sh'
step "policy rules" bash -c 'bash tests/rules-test.sh && bash tests/rules.sh'
step "test machine" bash -c "bash $H build && bash $H up && bash tests/harness.sh"
if [ "$failed" -eq 0 ]; then
  step "lint" in_harness 'bash tests/lint-test.sh'
  step "install" in_harness 'bash scripts/install.sh'
  step "smoke" in_harness 'bash tests/smoke.sh'
  step "backup and restore" in_harness 'bash tests/backup-restore.sh'
  step "auto-update and roll back" in_harness 'bash tests/rollback.sh'
fi
if [ "$failed" -ne 0 ]; then
  mkdir -p ci-logs
  bash $H exec 'podman ps -a; journalctl --user --no-pager -n 2000' > ci-logs/user-journal.txt 2>&1 || true
  bash $H logs > ci-logs/system-journal.txt 2>&1 || true
fi
printf '\n%s\n' "$([ "$failed" -eq 0 ] && echo 'ALL SUITES PASSED' || echo "$failed SUITE(S) FAILED") in ${SECONDS}s"
exit "$failed"
