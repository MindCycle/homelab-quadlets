#!/usr/bin/env bash
# Checks the installed stack. Runs inside the harness after scripts/install.sh.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
URL=http://127.0.0.1:8080
APPS="postgres miniflux searxng caddy"

miniflux_ok() { [ "$(curl -fsS --max-time 5 $URL/healthcheck)" = "OK" ]; }
all_healthy() {
  local a
  for a in $APPS; do podman ps --filter name="^$a\$" --format '{{.Status}}' | grep -q '(healthy)' || return 1; done
}

test_miniflux_healthy() { wait_for 300 miniflux_ok && ok miniflux_healthy || fail miniflux_healthy "no OK from $URL/healthcheck"; }
test_search_healthy() {
  local out; out=$(curl -fsS --max-time 10 $URL/search/healthz 2>&1)
  [ "$out" = "OK" ] && ok search_healthy || fail search_healthy "$out"
}
test_all_healthy() { wait_for 180 all_healthy && ok all_healthy || fail all_healthy "$(podman ps --format '{{.Names}} {{.Status}}')"; }
test_only_proxy_published() {
  # podman port lists only published ports (not ports an image merely exposes).
  local a out=""
  for a in $APPS; do out+="$a:$(podman port "$a" | tr '\n' ' ')|"; done
  [ "$out" = "postgres:|miniflux:|searxng:|caddy:8080/tcp -> 127.0.0.1:8080 |" ] && ok only_proxy_published || fail only_proxy_published "$out"
}
test_password_not_in_inspect() {
  local pw; pw=$(podman secret inspect --showsecret --format '{{.SecretData}}' pg-password)
  if [ -n "$pw" ] && ! podman inspect postgres miniflux | grep -qF "$pw"; then ok password_not_in_inspect
  else fail password_not_in_inspect "password visible in podman inspect (or empty secret)"; fi
}
test_install_twice_keeps_secrets() {
  local before after
  before=$(podman secret ls --format '{{.Name}} {{.ID}}' | sort)
  bash scripts/install.sh >/dev/null 2>&1
  after=$(podman secret ls --format '{{.Name}} {{.ID}}' | sort)
  if [ "$before" = "$after" ] && wait_for 120 miniflux_ok; then ok install_twice_keeps_secrets
  else fail install_twice_keeps_secrets "secrets changed or app unhealthy: $before / $after"; fi
}
test_starts_without_login() {
  # Quadlet units are generated, so "enabled" shows as "generated" and the [Install] section
  # makes default.target pull them in at boot (with linger, no login needed).
  [ "$(systemctl --user is-enabled caddy.service 2>&1)" = "generated" ] || { fail starts_without_login "caddy not generated"; return; }
  systemctl --user list-dependencies default.target --plain | grep -q caddy.service || { fail starts_without_login "default.target doesn't pull caddy"; return; }
  systemctl --user stop caddy miniflux searxng postgres
  systemctl --user start default.target
  wait_for 180 miniflux_ok && ok starts_without_login || fail starts_without_login "not healthy after default.target"
}
test_proxy_502_when_app_down() {
  systemctl --user stop miniflux.service
  local code; code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 $URL/)
  systemctl --user start miniflux.service
  wait_for 120 miniflux_ok
  [ "$code" = "502" ] && ok proxy_502_when_app_down || fail proxy_502_when_app_down "got $code"
}
test_auto_update_timer_enabled() {
  # AutoUpdate=registry is only a label; podman-auto-update.timer is what runs the updates.
  systemctl --user list-timers podman-auto-update.timer --no-pager | grep -q podman-auto-update.service \
    && ok auto_update_timer_enabled || fail auto_update_timer_enabled "podman-auto-update.timer not scheduled"
}
test_env_secret_not_in_inspect() {
  local v; v=$(podman secret inspect --showsecret --format '{{.SecretData}}' searxng-secret)
  if [ -n "$v" ] && ! podman inspect searxng | grep -qF "$v"; then ok env_secret_not_in_inspect
  else fail env_secret_not_in_inspect "SearXNG secret visible in podman inspect (or empty secret)"; fi
}
run_tests
