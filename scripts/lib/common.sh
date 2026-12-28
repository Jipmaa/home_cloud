#!/usr/bin/env bash

project_error() {
  echo "ERROR: $*" >&2
  return 1
}

load_project_env() {
  PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
  cd "$PROJECT_ROOT"
  [[ -f "$PROJECT_ROOT/.env" && ! -L "$PROJECT_ROOT/.env" ]] \
    || { project_error "Missing regular .env file in $PROJECT_ROOT."; return 1; }

  local mode
  mode=$(stat -c '%a' "$PROJECT_ROOT/.env") \
    || { project_error "Could not inspect .env permissions."; return 1; }
  (( (8#$mode & 077) == 0 )) \
    || { project_error ".env must not be readable or writable by group/others; run chmod 600 .env."; return 1; }

  # .env is maintained by the owner and must contain simple shell assignments.
  set -a
  # shellcheck disable=SC1091
  source "$PROJECT_ROOT/.env"
  set +a
}

require_config_value() {
  local name="$1" value="${!1-}"
  [[ -n "$value" ]] || { project_error "Set $name in .env."; return 1; }
  [[ "$value" != *REPLACE_WITH* && "$value" != *example-tailnet* ]] \
    || { project_error "Replace the example value for $name in .env."; return 1; }
}

validate_linux_path() {
  local name="$1" value="${!1-}"
  require_config_value "$name" || return 1
  [[ "$value" == /* ]] || { project_error "$name must be an absolute Linux path."; return 1; }
  [[ "$value" != *'\'* && ! "$value" =~ ^[A-Za-z]: ]] \
    || { project_error "$name contains a Windows path; use an absolute Linux path."; return 1; }
  [[ "/$value/" != *"/../"* ]] || { project_error "$name must not contain a '..' path component."; return 1; }
}

validate_main_env() {
  local name
  for name in POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD REDIS_HOST_PASSWORD \
      NEXTCLOUD_ADMIN_USER NEXTCLOUD_ADMIN_PASSWORD NEXTCLOUD_TRUSTED_DOMAINS \
      NEXTCLOUD_IMAGE HDD_MOUNT_PATH HDD_MOUNT_UUID NEXTCLOUD_DATA_PATH NEXTCLOUD_HTTP_PORT \
      NEXTCLOUD_MIN_FREE_GIB; do
    require_config_value "$name" || return 1
  done

  [[ "$NEXTCLOUD_IMAGE" =~ ^nextcloud:[0-9]+\.[0-9]+\.[0-9]+-apache$ ]] \
    || { project_error "NEXTCLOUD_IMAGE must be a pinned nextcloud:x.y.z-apache image tag."; return 1; }
  [[ "$NEXTCLOUD_TRUSTED_DOMAINS" =~ ^[A-Za-z0-9.-]+$ ]] \
    || { project_error "NEXTCLOUD_TRUSTED_DOMAINS must be one DNS hostname without spaces or a URL scheme."; return 1; }
  if [[ -n "${NEXTCLOUD_TRUSTED_PROXIES:-}" ]]; then
    [[ "$NEXTCLOUD_TRUSTED_PROXIES" =~ ^[A-Fa-f0-9.:/]+$ ]] \
      || { project_error "NEXTCLOUD_TRUSTED_PROXIES must be one IP address or CIDR, not a broad proxy range."; return 1; }
  fi
  [[ "$HDD_MOUNT_UUID" =~ ^[A-Fa-f0-9-]+$ ]] \
    || { project_error "HDD_MOUNT_UUID must be the filesystem UUID of the Pi HDD."; return 1; }
  [[ "$NEXTCLOUD_HTTP_PORT" =~ ^[0-9]+$ ]] && (( NEXTCLOUD_HTTP_PORT >= 1 && NEXTCLOUD_HTTP_PORT <= 65535 )) \
    || { project_error "NEXTCLOUD_HTTP_PORT must be between 1 and 65535."; return 1; }
  [[ "$NEXTCLOUD_MIN_FREE_GIB" =~ ^[0-9]+$ ]] && (( NEXTCLOUD_MIN_FREE_GIB > 0 )) \
    || { project_error "NEXTCLOUD_MIN_FREE_GIB must be a positive integer."; return 1; }

  validate_linux_path HDD_MOUNT_PATH || return 1
  validate_linux_path NEXTCLOUD_DATA_PATH || return 1
  [[ "$HDD_MOUNT_PATH" != / ]] || { project_error "HDD_MOUNT_PATH cannot be the system root."; return 1; }
  [[ "$NEXTCLOUD_DATA_PATH" == "$HDD_MOUNT_PATH/"* ]] \
    || { project_error "NEXTCLOUD_DATA_PATH must be inside HDD_MOUNT_PATH."; return 1; }
  [[ "$NEXTCLOUD_DATA_PATH" != "$HDD_MOUNT_PATH/" ]] \
    || { project_error "NEXTCLOUD_DATA_PATH must be a dedicated subdirectory of HDD_MOUNT_PATH."; return 1; }

  [[ "$POSTGRES_PASSWORD" != "$REDIS_HOST_PASSWORD" && "$POSTGRES_PASSWORD" != "$NEXTCLOUD_ADMIN_PASSWORD" \
      && "$REDIS_HOST_PASSWORD" != "$NEXTCLOUD_ADMIN_PASSWORD" ]] \
    || { project_error "PostgreSQL, Redis and Nextcloud admin passwords must be different values."; return 1; }
}

validate_backup_env() {
  local name
  for name in BACKUP_REMOTE_HOST BACKUP_REMOTE_USER BACKUP_REMOTE_HDD_MOUNT_PATH \
      BACKUP_REMOTE_REPOSITORY_PATH RESTIC_PASSWORD_FILE BACKUP_STAGING_DIR \
      BACKUP_KEEP_LAST BACKUP_KEEP_WITHIN BACKUP_REMOTE_MIN_FREE_GIB BACKUP_STAGING_MIN_FREE_GIB; do
    require_config_value "$name" || return 1
  done

  validate_linux_path BACKUP_REMOTE_HDD_MOUNT_PATH || return 1
  validate_linux_path BACKUP_REMOTE_REPOSITORY_PATH || return 1
  validate_linux_path RESTIC_PASSWORD_FILE || return 1
  validate_linux_path BACKUP_STAGING_DIR || return 1
  [[ "$BACKUP_REMOTE_REPOSITORY_PATH" == "${BACKUP_REMOTE_HDD_MOUNT_PATH%/}/"* ]] \
    || { project_error "BACKUP_REMOTE_REPOSITORY_PATH must be inside the laptop HDD mount."; return 1; }
  [[ "$BACKUP_KEEP_LAST" =~ ^[0-9]+$ ]] && (( BACKUP_KEEP_LAST >= 32 )) \
    || { project_error "BACKUP_KEEP_LAST must be an integer of at least 32."; return 1; }
  [[ "$BACKUP_KEEP_WITHIN" =~ ^[0-9]+d$ ]] && (( ${BACKUP_KEEP_WITHIN%d} >= 30 )) \
    || { project_error "BACKUP_KEEP_WITHIN must retain at least 30 days (for example 32d)."; return 1; }
  [[ "$BACKUP_REMOTE_MIN_FREE_GIB" =~ ^[0-9]+$ ]] && (( BACKUP_REMOTE_MIN_FREE_GIB > 0 )) \
    || { project_error "BACKUP_REMOTE_MIN_FREE_GIB must be a positive integer."; return 1; }
  [[ "$BACKUP_STAGING_MIN_FREE_GIB" =~ ^[0-9]+$ ]] && (( BACKUP_STAGING_MIN_FREE_GIB > 0 )) \
    || { project_error "BACKUP_STAGING_MIN_FREE_GIB must be a positive integer."; return 1; }
}

validate_primary_storage() {
  local require_marker="${1:-no}" mount_target data_target actual_uuid expected_mount actual_mount data_path
  command -v findmnt >/dev/null || { project_error "findmnt from util-linux is required."; return 1; }
  command -v mountpoint >/dev/null || { project_error "mountpoint from util-linux is required."; return 1; }
  mountpoint -q -- "$HDD_MOUNT_PATH" || { project_error "The Pi HDD is not mounted at $HDD_MOUNT_PATH."; return 1; }

  expected_mount=$(realpath -m -- "$HDD_MOUNT_PATH") || { project_error "Could not resolve HDD_MOUNT_PATH."; return 1; }
  actual_mount=$(realpath -m -- "$(findmnt -n -o TARGET -T "$HDD_MOUNT_PATH")") \
    || { project_error "Could not identify the mounted HDD target."; return 1; }
  [[ "$actual_mount" == "$expected_mount" ]] \
    || { project_error "HDD_MOUNT_PATH is not the mount target expected by .env."; return 1; }
  actual_uuid=$(findmnt -n -o UUID -T "$HDD_MOUNT_PATH" | tr -d '[:space:]') \
    || { project_error "Could not read the HDD filesystem UUID."; return 1; }
  [[ "$actual_uuid" == "$HDD_MOUNT_UUID" ]] \
    || { project_error "Mounted HDD UUID '$actual_uuid' does not match HDD_MOUNT_UUID."; return 1; }

  [[ -d "$NEXTCLOUD_DATA_PATH" ]] \
    || { project_error "NEXTCLOUD_DATA_PATH must exist on the mounted HDD: $NEXTCLOUD_DATA_PATH."; return 1; }
  data_path=$(realpath -e -- "$NEXTCLOUD_DATA_PATH") || { project_error "Could not resolve NEXTCLOUD_DATA_PATH."; return 1; }
  [[ "$data_path" == "$expected_mount/"* ]] \
    || { project_error "NEXTCLOUD_DATA_PATH resolves outside the HDD mount."; return 1; }
  mount_target=$(realpath -m -- "$(findmnt -n -o TARGET -T "$data_path")") \
    || { project_error "Could not identify the filesystem containing NEXTCLOUD_DATA_PATH."; return 1; }
  data_target=$(realpath -m -- "$mount_target")
  [[ "$data_target" == "$expected_mount" ]] \
    || { project_error "NEXTCLOUD_DATA_PATH is on '$data_target', not the expected HDD '$expected_mount'."; return 1; }

  if [[ "$require_marker" == yes && ! -f "$data_path/.ocdata" ]]; then
    project_error "Nextcloud marker .ocdata is missing from $data_path."
    return 1
  fi
  printf 'HDD OK: %s (UUID %s), Nextcloud data: %s\n' "$expected_mount" "$actual_uuid" "$data_path"
}

acquire_maintenance_lock() {
  if [[ "${NEXTCLOUD_OPERATION_LOCK_HELD:-0}" == 1 ]]; then
    return 0
  fi
  command -v flock >/dev/null || { project_error "flock from util-linux is required."; return 1; }
  exec 9>/run/lock/nextcloud-pi-maintenance.lock
  flock -n 9 || { project_error "Another backup, restore or update operation is already running."; return 1; }
}
