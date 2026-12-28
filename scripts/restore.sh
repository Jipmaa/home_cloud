#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can restore file ownership and use the root SSH key." >&2; exit 1; }

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env
validate_backup_env
validate_primary_storage no
acquire_maintenance_lock

[[ -r "$RESTIC_PASSWORD_FILE" ]] || { echo "Restic password file is not readable." >&2; exit 1; }
command -v restic >/dev/null || { echo "restic is required on the Pi." >&2; exit 1; }

target="$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST"
repository="sftp:$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST:$BACKUP_REMOTE_REPOSITORY_PATH"
printf -v quoted_mount '%q' "$BACKUP_REMOTE_HDD_MOUNT_PATH"
printf -v quoted_repo '%q' "$BACKUP_REMOTE_REPOSITORY_PATH"
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "$target" \
  "mountpoint -q -- $quoted_mount && test -d $quoted_repo && test -r $quoted_repo" \
  || { echo "Remote HDD/repository check failed." >&2; exit 1; }

export RESTIC_REPOSITORY="$repository"
export RESTIC_PASSWORD_FILE
snapshot=${1:-latest}
restic snapshots --tag nextcloud
restore_stage=$(mktemp -d /var/tmp/nextcloud-restore.XXXXXX)
cleanup() { rm -rf -- "$restore_stage"; }
trap cleanup EXIT
restic dump "$snapshot" "$BACKUP_STAGING_DIR/database.dump" > "$restore_stage/database.dump"
restic dump "$snapshot" "$BACKUP_STAGING_DIR/config.tar.gz" > "$restore_stage/config.tar.gz"
restic dump "$snapshot" "$BACKUP_STAGING_DIR/apps.tar.gz" > "$restore_stage/apps.tar.gz"
restic dump "$snapshot" "$BACKUP_STAGING_DIR/manifest.txt" > "$restore_stage/manifest.txt"
tar -tzf "$restore_stage/config.tar.gz" >/dev/null
tar -tzf "$restore_stage/apps.tar.gz" >/dev/null
restic dump "$snapshot" "$NEXTCLOUD_DATA_PATH/.ocdata" >/dev/null

snapshot_image=$(sed -n 's/^NEXTCLOUD_IMAGE=//p' "$restore_stage/manifest.txt")
snapshot_version=$(sed -n 's/^NEXTCLOUD_VERSION=//p' "$restore_stage/manifest.txt")
snapshot_postgres_version=$(sed -n 's/^POSTGRES_VERSION=//p' "$restore_stage/manifest.txt")
[[ -n "$snapshot_image" && -n "$snapshot_version" && -n "$snapshot_postgres_version" ]] \
  || { echo "Backup manifest is missing application/database version information." >&2; exit 1; }
[[ "$NEXTCLOUD_IMAGE" == "$snapshot_image" ]] || {
  echo "Configured NEXTCLOUD_IMAGE '$NEXTCLOUD_IMAGE' does not match snapshot image '$snapshot_image'. Set the matching image before restoring." >&2
  exit 1
}

echo "Snapshot $snapshot contains Nextcloud $snapshot_version ($snapshot_image)."
echo "Snapshot PostgreSQL version: $snapshot_postgres_version."
echo "WARNING: This replaces the live Nextcloud database, config, apps and user data with this snapshot."
read -r -p "Type RESTORE to continue: " answer
[[ "$answer" == RESTORE ]] || { echo "Cancelled."; exit 1; }

docker compose up -d db redis
until docker compose exec -T db pg_isready -U "$POSTGRES_USER" -d postgres; do sleep 2; done
current_postgres_version=$(docker compose exec -T db psql -U "$POSTGRES_USER" -d postgres -Atc 'SHOW server_version')
snapshot_postgres_major=${snapshot_postgres_version%%.*}
current_postgres_major=${current_postgres_version%%.*}
[[ "$snapshot_postgres_major" == "$current_postgres_major" ]] || {
  echo "PostgreSQL major version mismatch: snapshot $snapshot_postgres_version, current server $current_postgres_version. Restore with a compatible PostgreSQL image." >&2
  exit 1
}
docker compose exec -T db pg_restore --list < "$restore_stage/database.dump" >/dev/null
docker compose stop cron app
restic restore "$snapshot" --target / --include "$NEXTCLOUD_DATA_PATH" --delete
docker compose run --rm --no-deps -T --entrypoint sh app -c \
  'find /var/www/html/config -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +'
docker compose run --rm --no-deps -T --entrypoint tar app -C /var/www/html -xzf - < "$restore_stage/config.tar.gz"
docker compose run --rm --no-deps -T --entrypoint sh app -c \
  'find /var/www/html/custom_apps -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +; find /var/www/html/themes -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + 2>/dev/null || true; tar -C /var/www/html -xzf -' \
  < "$restore_stage/apps.tar.gz"
docker compose exec -T db dropdb -U "$POSTGRES_USER" --if-exists --force --maintenance-db=postgres "$POSTGRES_DB"
docker compose exec -T db createdb -U "$POSTGRES_USER" --maintenance-db=postgres -O "$POSTGRES_USER" "$POSTGRES_DB"
docker compose exec -T -i db pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner < "$restore_stage/database.dump"
docker compose start app cron
"$PWD/scripts/healthcheck.sh"
echo "Restore completed. Review the Nextcloud logs and verify representative files."
