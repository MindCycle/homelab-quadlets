#!/usr/bin/env bash
# Installs the stack for the current (non-root) user and starts it. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")/.."
units=${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd
conf=${XDG_CONFIG_HOME:-$HOME/.config}/homelab-quadlets
mkdir -p "$units" "$conf/searxng"
install -m 0644 quadlets/* "$units/"
install -m 0644 config/Caddyfile "$conf/Caddyfile"
install -m 0644 config/searxng/settings.yml "$conf/searxng/settings.yml"
install -m 0644 config/pg-backup.sh "$conf/pg-backup.sh"
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
install -m 0644 systemd/*.timer "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/"
bash scripts/make-secrets.sh
systemctl --user daemon-reload
systemctl --user start caddy.service
systemctl --user enable --now pg-backup.timer >/dev/null 2>&1
# AutoUpdate=registry is only a label: this timer is what runs podman auto-update (daily).
systemctl --user enable --now podman-auto-update.timer >/dev/null 2>&1
echo "installed: http://127.0.0.1:8080/"
