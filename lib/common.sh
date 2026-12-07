#!/usr/bin/env bash
# Shared helpers: logging, locking, alerting. Source this file; do not execute it.

# shellcheck disable=SC2034
OPS_VERSION="1.0.0"

log() {
  local level="$1"; shift
  printf '%s [%s] %s: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$level" "${SCRIPT_NAME:-ops}" "$*" >&2
  if command -v logger >/dev/null 2>&1; then
    logger -t "${SCRIPT_NAME:-ops}" -p "user.${level,,}" -- "$*" 2>/dev/null || true
  fi
}
info()  { log INFO "$@"; }
warn()  { log WARNING "$@"; }
error() { log ERR "$@"; }
die()   { error "$@"; exit 1; }

require_root() {
  [[ ${EUID:-$(id -u)} -eq 0 ]] || die "must run as root"
}

# Prevent two copies of the same job running at once (cron/timer overlap).
acquire_lock() {
  local name="$1"
  local lock_dir="${OPS_LOCK_DIR:-/run/lock}"
  exec 9>"${lock_dir}/${name}.lock" || die "cannot open lock file"
  flock -n 9 || die "another ${name} run is in progress"
}

# Send an alert to a Microsoft Teams / Slack compatible webhook if configured.
notify() {
  local message="$1"
  [[ -n "${OPS_WEBHOOK_URL:-}" ]] || return 0
  curl -fsS -m 10 -H 'Content-Type: application/json' \
    -d "{\"text\": \"[$(hostname -s)] ${message//\"/\\\"}\"}" \
    "$OPS_WEBHOOK_URL" >/dev/null || warn "webhook notification failed"
}

# Load /etc/ops-automation.conf (KEY=VALUE) if present.
load_config() {
  local file="${OPS_CONFIG:-/etc/ops-automation.conf}"
  if [[ -r "$file" ]]; then
    # shellcheck disable=SC1090
    source "$file"
  fi
}
