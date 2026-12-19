#!/usr/bin/env bash
# Checks tests/lint.sh rejects a broken unit and accepts quadlets/. Runs inside the harness.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
test_lint_rejects_typo() {
  bash tests/lint.sh tests/fixtures/lint-bad >/dev/null 2>&1 && fail lint_rejects_typo "exit 0" || ok lint_rejects_typo
}
test_lint_accepts_stack() {
  local out; out=$(bash tests/lint.sh 2>&1) && ok lint_accepts_stack || fail lint_accepts_stack "$out"
}
run_tests
