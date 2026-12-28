#!/usr/bin/env bash
set -Eeuo pipefail
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can use the root SSH key and Docker." >&2; exit 1; }

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env
validate_primary_storage yes
acquire_maintenance_lock

current_version=$(docker compose exec -T -u www-data app php occ status --output=json \
  | sed -nE 's/.*"versionstring"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')
current_major=$(sed -nE 's/^([0-9]+)\..*/\1/p' <<< "$current_version")
target_major=$(sed -nE 's/^nextcloud:([0-9]+)\..*/\1/p' <<< "$NEXTCLOUD_IMAGE")
[[ "$current_major" =~ ^[0-9]+$ && "$target_major" =~ ^[0-9]+$ ]] || {
  echo "Could not determine installed and target Nextcloud major versions." >&2
  exit 1
}
(( target_major >= current_major && target_major <= current_major + 1 )) || {
  echo "Refusing Nextcloud major-version jump/downgrade: installed $current_version, configured image $NEXTCLOUD_IMAGE." >&2
  echo "Upgrade only one major version at a time after reviewing Nextcloud requirements." >&2
  exit 1
}

echo "Updating from Nextcloud $current_version to image $NEXTCLOUD_IMAGE; review release notes and PostgreSQL requirements first."
NEXTCLOUD_OPERATION_LOCK_HELD=1 "$PROJECT_ROOT/scripts/backup.sh"
docker compose pull
docker compose up -d --remove-orphans
"$PROJECT_ROOT/scripts/healthcheck.sh"
echo "Update completed. Keep the backup until the new release has been verified."
