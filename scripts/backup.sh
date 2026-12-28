#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can use the root SSH key and Docker." >&2; exit 1; }

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env
validate_backup_env
validate_primary_storage yes
acquire_maintenance_lock

[[ -r "$RESTIC_PASSWORD_FILE" ]] || { echo "Restic password file is not readable: $RESTIC_PASSWORD_FILE" >&2; exit 1; }
command -v restic >/dev/null || { echo "restic is required on the Pi." >&2; exit 1; }
command -v ssh >/dev/null || { echo "OpenSSH client is required on the Pi." >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is required to inspect Restic snapshot metadata." >&2; exit 1; }

target="$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST"
repository="sftp:$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST:$BACKUP_REMOTE_REPOSITORY_PATH"
printf -v quoted_mount '%q' "$BACKUP_REMOTE_HDD_MOUNT_PATH"
printf -v quoted_repo '%q' "$BACKUP_REMOTE_REPOSITORY_PATH"

export RESTIC_REPOSITORY="$repository"
export RESTIC_PASSWORD_FILE
snapshots_json=$(restic snapshots --json --tag nextcloud) || { echo "Restic repository is unavailable or not initialized." >&2; exit 1; }
snapshot_count=$(python3 -c 'import json,sys; print(len(json.load(sys.stdin)))' <<< "$snapshots_json")

mkdir -p "$BACKUP_STAGING_DIR"
chmod 700 "$BACKUP_STAGING_DIR"
staging_free_kb=$(df -Pk -- "$BACKUP_STAGING_DIR" | awk 'NR==2 {print $4}')
staging_min_kb=$((BACKUP_STAGING_MIN_FREE_GIB * 1024 * 1024))
[[ "$staging_free_kb" =~ ^[0-9]+$ ]] && (( staging_free_kb >= staging_min_kb )) \
  || { echo "Backup staging filesystem has less than ${BACKUP_STAGING_MIN_FREE_GIB} GiB free." >&2; exit 1; }

source_size_kb=$(du -sk -- "$NEXTCLOUD_DATA_PATH" | awk 'NR==1 {print $1}')
remote_min_kb=$((BACKUP_REMOTE_MIN_FREE_GIB * 1024 * 1024))
if (( snapshot_count == 0 )); then
  remote_min_kb=$((remote_min_kb + source_size_kb))
fi
remote_free_kb=$(ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "$target" \
  "mountpoint -q -- $quoted_mount && test -d $quoted_repo && df -Pk -- $quoted_mount | awk 'NR==2 {print \$4}'") \
  || { echo "Remote HDD/repository check failed. Verify Tailscale, SSH and the laptop mount." >&2; exit 1; }
[[ "$remote_free_kb" =~ ^[0-9]+$ ]] && (( remote_free_kb >= remote_min_kb )) \
  || { echo "Remote HDD free space is below the safety threshold (${remote_min_kb} KiB required)." >&2; exit 1; }

database_size_bytes=$(docker compose exec -T db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc 'SELECT pg_database_size(current_database())')
apps_size_kb=$(docker compose exec -T app sh -c \
  'du -sk /var/www/html/config /var/www/html/custom_apps /var/www/html/themes 2>/dev/null || true' \
  | awk '{total += $1} END {print total + 0}')
[[ "$database_size_bytes" =~ ^[0-9]+$ && "$apps_size_kb" =~ ^[0-9]+$ ]] \
  || { echo "Could not estimate temporary backup space requirements." >&2; exit 1; }
estimated_staging_kb=$((database_size_bytes / 1024 + apps_size_kb + 1024 * 1024))
(( estimated_staging_kb > staging_min_kb )) && staging_min_kb=$estimated_staging_kb
(( staging_free_kb >= staging_min_kb )) \
  || { echo "Backup staging requires at least ${staging_min_kb} KiB free for the database and app archives." >&2; exit 1; }

rm -f -- "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz" \
  "$BACKUP_STAGING_DIR/apps.tar.gz" "$BACKUP_STAGING_DIR/manifest.txt"
maintenance_enabled=0
cron_stopped=0
cleanup() {
  if (( maintenance_enabled )); then
    docker compose exec -T -u www-data app php occ maintenance:mode --off || echo "WARNING: could not disable maintenance mode." >&2
  fi
  if (( cron_stopped )); then
    docker compose start cron || echo "WARNING: could not restart the Nextcloud cron service." >&2
  fi
  rm -f -- "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz"
  rm -f -- "$BACKUP_STAGING_DIR/apps.tar.gz" "$BACKUP_STAGING_DIR/manifest.txt"
}
trap cleanup EXIT

docker compose stop cron
cron_stopped=1
docker compose exec -T -u www-data app php occ maintenance:mode --on
maintenance_enabled=1
docker compose exec -T db pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc > "$BACKUP_STAGING_DIR/database.dump"
docker compose exec -T app tar -C /var/www/html -czf - config > "$BACKUP_STAGING_DIR/config.tar.gz"
docker compose exec -T app sh -c 'cd /var/www/html && if [ -d themes ]; then tar -czf - custom_apps themes; else tar -czf - custom_apps; fi' \
  > "$BACKUP_STAGING_DIR/apps.tar.gz"
app_id=$(docker compose ps -q app)
nextcloud_version=$(docker compose exec -T -u www-data app php occ status --output=json \
  | sed -nE 's/.*"versionstring"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')
[[ -n "$nextcloud_version" ]] || { echo "Could not read the installed Nextcloud version." >&2; exit 1; }
nextcloud_image=$(docker inspect --format '{{.Config.Image}}' "$app_id")
postgres_version=$(docker compose exec -T db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc 'SHOW server_version')
printf 'NEXTCLOUD_VERSION=%s\nNEXTCLOUD_IMAGE=%s\nPOSTGRES_VERSION=%s\n' \
  "$nextcloud_version" "$nextcloud_image" "$postgres_version" \
  > "$BACKUP_STAGING_DIR/manifest.txt"
restic backup --tag nextcloud "$NEXTCLOUD_DATA_PATH" \
  "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz" \
  "$BACKUP_STAGING_DIR/apps.tar.gz" "$BACKUP_STAGING_DIR/manifest.txt"
docker compose exec -T -u www-data app php occ maintenance:mode --off
maintenance_enabled=0
docker compose start cron
cron_stopped=0
trap - EXIT
rm -f -- "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz" \
  "$BACKUP_STAGING_DIR/apps.tar.gz" "$BACKUP_STAGING_DIR/manifest.txt"

restic forget --tag nextcloud --keep-last "$BACKUP_KEEP_LAST" --keep-within "$BACKUP_KEEP_WITHIN" --prune
echo "Encrypted remote Nextcloud backup completed and retention applied."
