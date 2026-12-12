#!/usr/bin/env bash
# Compressed, checksummed backups with retention and optional off-site copy to Azure Blob.
# Usage: backup.sh -s "/etc /var/www" -d /backup [-r 14] [-n name] [-N|--dry-run]
#        -N / --dry-run: show sources, archive name and retention deletions; write nothing
set -euo pipefail
export SCRIPT_NAME=backup
# shellcheck source=lib/common.sh
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
load_config

SOURCES="${BACKUP_SOURCES:-/etc}"
DEST="${BACKUP_DEST:-/backup}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"
NAME="${BACKUP_NAME:-$(hostname -s)}"
DRY_RUN=0

usage() { sed -n '2,4p' "$0"; exit 2; }
# getopts has no long options: map --dry-run to -N
args=()
for arg in "$@"; do
  case "$arg" in
    --dry-run) args+=("-N") ;;
    --help) args+=("-h") ;;
    *) args+=("$arg") ;;
  esac
done
set -- "${args[@]+"${args[@]}"}"
while getopts ":s:d:r:n:Nh" opt; do
  case "$opt" in
    s) SOURCES="$OPTARG" ;;
    d) DEST="$OPTARG" ;;
    r) RETENTION_DAYS="$OPTARG" ;;
    n) NAME="$OPTARG" ;;
    N) DRY_RUN=1 ;;
    *) usage ;;
  esac
done

[[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]] || die "retention must be a number of days"
if (( ! DRY_RUN )); then
  acquire_lock "backup-${NAME}"
  mkdir -p "$DEST"
fi

stamp=$(date -u +%Y%m%dT%H%M%SZ)
archive="${DEST}/${NAME}-${stamp}.tar.gz"
read -r -a requested <<<"$SOURCES"
src_array=()
for src in "${requested[@]}"; do
  if [[ -e "$src" ]]; then
    src_array+=("${src#/}")   # archive relative paths; restore with: tar -xzf ARCHIVE -C /
  else
    warn "skipping missing source $src"
  fi
done
(( ${#src_array[@]} > 0 )) || die "none of the backup sources exist: $SOURCES"

if (( DRY_RUN )); then
  info "dry run: nothing will be written or deleted"
  echo "sources:     ${src_array[*]/#//}"
  echo "destination: ${DEST}"
  echo "archive:     ${archive}"
  echo "retention:   files older than ${RETENTION_DAYS} days would be deleted:"
  if [[ -d "$DEST" ]]; then
    expired=$(find "$DEST" -maxdepth 1 -name "${NAME}-*.tar.gz*" -mtime +"$RETENTION_DAYS" -print | sort)
  else
    expired=""
  fi
  if [[ -n "$expired" ]]; then
    while IFS= read -r f; do echo "  $f"; done <<<"$expired"
  else
    echo "  (none)"
  fi
  exit 0
fi

info "backing up ${SOURCES} to ${archive}"
tar --create --gzip --file "$archive" -C / --warning=no-file-changed "${src_array[@]}" \
  || [[ $? -eq 1 ]]   # exit 1 = files changed while reading; archive is still usable
(cd "$DEST" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256")

# Verify the archive is readable before trusting it
tar --list --gzip --file "$archive" >/dev/null || die "archive verification failed: $archive"
(cd "$DEST" && sha256sum --quiet -c "$(basename "$archive").sha256") || die "checksum mismatch"
info "verified $(du -h "$archive" | cut -f1) archive"

# Off-site copy (Azure Blob, using the VM's managed identity)
if [[ -n "${BACKUP_AZURE_CONTAINER_URL:-}" ]] && command -v azcopy >/dev/null 2>&1; then
  if AZCOPY_AUTO_LOGIN_TYPE=MSI azcopy copy "$archive*" "$BACKUP_AZURE_CONTAINER_URL" --log-level ERROR; then
    info "copied off-site"
  else
    warn "off-site copy failed"
    notify "backup off-site copy failed for ${NAME}"
  fi
fi

deleted=$(find "$DEST" -maxdepth 1 -name "${NAME}-*.tar.gz*" -mtime +"$RETENTION_DAYS" -print -delete | wc -l)
info "retention: removed ${deleted} file(s) older than ${RETENTION_DAYS} days"
