#!/usr/bin/env bash
# Install the scripts to /opt/ops-automation and enable the systemd timers.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

PREFIX=/opt/ops-automation
SRC="$(cd "$(dirname "$0")" && pwd)"

install -d "$PREFIX/bin" "$PREFIX/lib"
find "$SRC/bin" -maxdepth 1 -type f -exec install -m 0755 -t "$PREFIX/bin/" {} +
install -m 0644 "$SRC"/lib/common.sh "$PREFIX/lib/"
[[ -f /etc/ops-automation.conf ]] || install -m 0600 "$SRC/config/ops-automation.conf.example" /etc/ops-automation.conf
install -m 0644 "$SRC"/systemd/*.service "$SRC"/systemd/*.timer /etc/systemd/system/

systemctl daemon-reload
systemctl enable --now ops-healthcheck.timer ops-backup.timer
systemctl list-timers 'ops-*' --no-pager
