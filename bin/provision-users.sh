#!/usr/bin/env bash
# Idempotent user provisioning from a CSV: username,full_name,groups,ssh_public_key,state
# state = present | absent. Re-running with the same file changes nothing.
# Usage: provision-users.sh users.csv [--dry-run]
set -euo pipefail
export SCRIPT_NAME=provision-users
# shellcheck source=lib/common.sh
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"

CSV="${1:?usage: provision-users.sh users.csv [--dry-run]}"
DRY_RUN=false
[[ "${2:-}" == "--dry-run" ]] && DRY_RUN=true
[[ -r "$CSV" ]] || die "cannot read $CSV"
$DRY_RUN || require_root

run() {
  if $DRY_RUN; then echo "DRY-RUN: $*"; else "$@"; fi
}

valid_name() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; }

changes=0
while IFS=, read -r user full_name groups key state; do
  [[ -z "$user" || "$user" == \#* || "$user" == username ]] && continue
  valid_name "$user" || { warn "skipping invalid username '$user'"; continue; }
  state="${state:-present}"

  if [[ "$state" == absent ]]; then
    if id "$user" >/dev/null 2>&1; then
      run usermod --lock --expiredate 1 "$user"
      info "locked and expired $user (home kept for audit)"
      changes=$((changes + 1))
    fi
    continue
  fi

  for g in ${groups//;/ }; do
    getent group "$g" >/dev/null || { run groupadd "$g"; changes=$((changes + 1)); }
  done

  if ! id "$user" >/dev/null 2>&1; then
    run useradd --create-home --shell /bin/bash --comment "$full_name" ${groups:+--groups "${groups//;/,}"} "$user"
    info "created $user"
    changes=$((changes + 1))
  elif [[ -n "$groups" ]]; then
    run usermod --append --groups "${groups//;/,}" "$user"
  fi

  if [[ -n "$key" ]]; then
    home=$(getent passwd "$user" | cut -d: -f6 || true)
    home="${home:-/home/$user}"
    if ! grep -qxF "$key" "$home/.ssh/authorized_keys" 2>/dev/null; then
      run install -d -m 700 -o "$user" -g "$user" "$home/.ssh"
      if $DRY_RUN; then echo "DRY-RUN: add key for $user"; else echo "$key" >> "$home/.ssh/authorized_keys"; fi
      run chown "$user:$user" "$home/.ssh/authorized_keys"
      run chmod 600 "$home/.ssh/authorized_keys"
      info "installed SSH key for $user"
      changes=$((changes + 1))
    fi
  fi
done < "$CSV"

info "done: ${changes} change(s)"
