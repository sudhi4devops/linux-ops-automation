#!/usr/bin/env bash
# Linux server health check: disk, inodes, memory, load, failed systemd units, NTP sync.
# Exit codes: 0 OK, 1 WARNING, 2 CRITICAL (Nagios/Icinga compatible).
# Usage: healthcheck.sh [--json]
set -euo pipefail
export SCRIPT_NAME=healthcheck
# shellcheck source=lib/common.sh
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
load_config

DISK_WARN="${DISK_WARN:-80}"
DISK_CRIT="${DISK_CRIT:-90}"
MEM_WARN="${MEM_WARN:-90}"
LOAD_WARN_PER_CPU="${LOAD_WARN_PER_CPU:-2}"

status=0
results=()

record() { # level check message
  local level="$1" check="$2" msg="$3"
  results+=("$level|$check|$msg")
  case "$level" in
    CRITICAL) status=2 ;;
    WARNING) [[ $status -lt 1 ]] && status=1 ;;
  esac
  return 0
}

check_disks() {
  while read -r use mount; do
    use=${use%\%}
    if (( use >= DISK_CRIT )); then record CRITICAL disk "$mount at ${use}%"
    elif (( use >= DISK_WARN )); then record WARNING disk "$mount at ${use}%"
    fi
  done < <(df -P -x tmpfs -x devtmpfs -x overlay -x squashfs | awk 'NR>1 {print $5, $6}')
  while read -r use mount; do
    use=${use%\%}
    [[ "$use" == "-" ]] && continue
    if (( use >= DISK_CRIT )); then record CRITICAL inodes "$mount inodes at ${use}%"; fi
  done < <(df -Pi -x tmpfs -x devtmpfs -x overlay -x squashfs | awk 'NR>1 {print $5, $6}')
}

check_memory() {
  local total avail used_pct
  total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
  used_pct=$(( (total - avail) * 100 / total ))
  if (( used_pct >= MEM_WARN )); then record WARNING memory "${used_pct}% used"; fi
}

check_load() {
  local cpus load1
  cpus=$(nproc)
  load1=$(cut -d' ' -f1 /proc/loadavg)
  if awk -v l="$load1" -v c="$cpus" -v f="$LOAD_WARN_PER_CPU" 'BEGIN {exit !(l > c * f)}'; then
    record WARNING load "load ${load1} on ${cpus} CPUs"
  fi
}

check_systemd() {
  command -v systemctl >/dev/null 2>&1 || return 0
  local failed
  failed=$(systemctl list-units --state=failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd, - || true)
  if [[ -n "$failed" ]]; then record CRITICAL systemd "failed units: $failed"; fi
}

check_time_sync() {
  command -v timedatectl >/dev/null 2>&1 || return 0
  if [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null || echo unknown)" == "no" ]]; then
    record WARNING ntp "clock not synchronised"
  fi
}

check_disks
check_memory
check_load
check_systemd
check_time_sync

labels=(OK WARNING CRITICAL)
if [[ "${1:-}" == "--json" ]]; then
  printf '{"host":"%s","status":"%s","issues":[' "$(hostname -s)" "${labels[$status]}"
  sep=""
  for r in "${results[@]+"${results[@]}"}"; do
    IFS='|' read -r level check msg <<<"$r"
    printf '%s{"level":"%s","check":"%s","message":"%s"}' "$sep" "$level" "$check" "$msg"
    sep=","
  done
  printf ']}\n'
else
  echo "${labels[$status]}: ${#results[@]} issue(s)"
  for r in "${results[@]+"${results[@]}"}"; do
    IFS='|' read -r level check msg <<<"$r"
    echo "  [$level] $check: $msg"
  done
fi

if (( status == 2 )); then notify "healthcheck CRITICAL: ${#results[@]} issue(s)"; fi
exit "$status"
