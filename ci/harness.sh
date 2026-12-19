#!/usr/bin/env bash
# Runs the test machine in Docker.
#   harness.sh build | up | exec "<command>" | down | logs
# exec runs the command as user "lab" with its systemd user session, in /src (the repo, read-only).
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=hq-harness
IMAGE=hq-harness:local
# Git Bash on Windows rewrites /paths in arguments; turn that off for docker.
export MSYS_NO_PATHCONV=1

case "${1:-}" in
  build) docker build -q -t "$IMAGE" -f ci/Containerfile ci >/dev/null ;;
  up)
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    docker run -d --name "$NAME" --privileged --cgroupns=host \
      -v /sys/fs/cgroup:/sys/fs/cgroup:rw -v "$PWD":/src:ro \
      --tmpfs /run --tmpfs /run/lock --tmpfs /tmp "$IMAGE" >/dev/null
    for _ in $(seq 60); do
      state=$(docker exec "$NAME" systemctl is-system-running 2>/dev/null || true)
      case "$state" in running|degraded)
        # Wait for the user's session (started by linger) to have its bus.
        for _ in $(seq 30); do docker exec "$NAME" test -S /run/user/1000/bus && exit 0; sleep 1; done
        echo "user session did not start" >&2; exit 1 ;;
      esac
      sleep 1
    done
    echo "systemd did not start: $state" >&2; exit 1 ;;
  exec)
    shift
    docker exec -u lab -e XDG_RUNTIME_DIR=/run/user/1000 \
      -e DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus -w /src "$NAME" bash -lc "$*" ;;
  root) shift; docker exec -w /src "$NAME" bash -lc "$*" ;;
  logs) docker exec "$NAME" journalctl --no-pager -n 300 ;;
  down) docker rm -f "$NAME" >/dev/null 2>&1 || true ;;
  *) echo "usage: $0 build|up|exec CMD|root CMD|logs|down" >&2; exit 2 ;;
esac
