#!/usr/bin/env bash
# Checks backups and restore. Runs inside the harness after scripts/install.sh.
set -u
cd "$(dirname "$0")/.."
. tests/lib.sh
URL=http://127.0.0.1:8080
PW=$(podman secret inspect --showsecret --format '{{.SecretData}}' miniflux-admin-password)
api() { curl -fsS --max-time 10 -u "admin:$PW" -H 'Content-Type: application/json' "$@"; }
in_volume() { podman run --rm -v backups:/backups:Z docker.io/library/busybox:1.37 sh -c "$1"; }
dumps() { in_volume 'ls /backups' | grep -c '\.dump$'; }
newest() { in_volume 'ls -1t /backups/*.dump | head -1' | xargs -r basename; }
miniflux_ok() { [ "$(curl -fsS --max-time 5 $URL/healthcheck)" = "OK" ]; }
user_exists() { api $URL/v1/users | jq -e --arg u "$1" 'any(.[]; .username == $u)' >/dev/null; }

delete_user() {
  local id; id=$(api $URL/v1/users | jq -r --arg u "$1" '.[] | select(.username==$u) | .id')
  [ -z "$id" ] || api -X DELETE "$URL/v1/users/$id" >/dev/null
}
test_round_trip() {
  delete_user restore-check
  api -X POST $URL/v1/users -d '{"username":"restore-check","password":"restore-check-pass-1"}' >/dev/null \
    || { fail round_trip "couldn't create user"; return; }
  systemctl --user start pg-backup.service || { fail round_trip "backup failed"; return; }
  delete_user restore-check
  user_exists restore-check && { fail round_trip "user not deleted"; return; }
  bash scripts/restore.sh "$(newest)" >/dev/null || { fail round_trip "restore failed"; return; }
  user_exists restore-check && ok round_trip || fail round_trip "user not back after restore"
}
test_retention() {
  local i
  for i in $(seq 9); do systemctl --user start pg-backup.service || { fail retention "run $i failed"; return; }; done
  local n tmp; n=$(dumps); tmp=$(in_volume 'ls /backups' | grep -c '\.tmp$')
  [ "$n" = 7 ] && [ "$tmp" = 0 ] && ok retention || fail retention "$n dumps, $tmp tmp files"
}
test_backup_fails_when_db_down() {
  local before; before=$(in_volume 'ls /backups | sort')
  systemctl --user stop postgres.service
  if systemctl --user start pg-backup.service 2>/dev/null; then r="backup succeeded with db down"; else r=""; fi
  local after; after=$(in_volume 'ls /backups | sort')
  systemctl --user start miniflux.service; wait_for 180 miniflux_ok
  [ -z "$r" ] && [ "$before" = "$after" ] && ok backup_fails_when_db_down || fail backup_fails_when_db_down "${r:-files changed}"
}
test_restore_refuses_empty_dump() {
  in_volume ': > /backups/bad.dump'
  delete_user after-backup
  api -X POST $URL/v1/users -d '{"username":"after-backup","password":"after-backup-pass-1"}' >/dev/null
  bash scripts/restore.sh bad.dump >/dev/null 2>&1; local code=$?
  in_volume 'rm -f /backups/bad.dump'
  [ "$code" = 2 ] && user_exists after-backup && ok restore_refuses_empty_dump || fail restore_refuses_empty_dump "exit $code"
}
test_restore_refuses_truncated_dump() {
  systemctl --user start pg-backup.service || { fail restore_refuses_truncated_dump "backup failed"; return; }
  delete_user after-backup
  api -X POST $URL/v1/users -d '{"username":"after-backup","password":"after-backup-pass-1"}' >/dev/null
  # Keep the table of contents but cut the data off halfway.
  podman run --rm -v backups:/backups docker.io/library/busybox:1.37 sh -c \
    'f=$(ls -1t /backups/*.dump | head -1); head -c $(( $(wc -c < "$f") / 2 )) "$f" > /backups/half.dump'
  bash scripts/restore.sh half.dump >/dev/null 2>&1; local code=$?
  in_volume 'rm -f /backups/half.dump'
  [ "$code" = 2 ] && user_exists after-backup && ok restore_refuses_truncated_dump || fail restore_refuses_truncated_dump "exit $code"
}
test_restore_refuses_path() {
  bash scripts/restore.sh ../etc/passwd >/dev/null 2>&1; local code=$?
  [ "$code" = 2 ] && ok restore_refuses_path || fail restore_refuses_path "exit $code"
}
test_timer_scheduled() {
  systemctl --user list-timers pg-backup.timer --no-pager | grep -q pg-backup.service && ok timer_scheduled || fail timer_scheduled "timer not listed"
}
run_tests
