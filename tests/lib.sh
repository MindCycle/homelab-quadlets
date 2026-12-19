# Shared test helpers. Source this file, define test_* functions, then call run_tests.
FAILURES=0
ok() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s: %s\n' "$1" "$2"; FAILURES=$((FAILURES + 1)); }
# wait_for SECONDS CMD... : retry CMD every 2 s until it succeeds or time runs out.
wait_for() {
  local end=$((SECONDS + $1)); shift
  until "$@" >/dev/null 2>&1; do
    [ "$SECONDS" -ge "$end" ] && return 1
    sleep 2
  done
}
run_tests() {
  local t
  for t in $(declare -F | awk '{print $3}' | grep '^test_'); do
    "$t"
  done
  [ "$FAILURES" -eq 0 ] && echo "all passed" || echo "$FAILURES failed"
  return "$FAILURES"
}
