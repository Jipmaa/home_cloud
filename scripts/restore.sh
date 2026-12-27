#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can restore file ownership and use the root SSH key." >&2; exit 1; }

cd "$(dirname "$(readlink -f "$0")")/.."
[[ -r .env ]] || { echo "Missing .env." >&2; exit 1; }
set -a; source .env; set +a
: "${HDD_MOUNT_PATH:?Set HDD_MOUNT_PATH in .env}"
: "${NEXTCLOUD_DATA_PATH:?Set NEXTCLOUD_DATA_PATH in .env}"
: "${BACKUP_REMOTE_HOST:?Set BACKUP_REMOTE_HOST in .env}"
: "${BACKUP_REMOTE_USER:?Set BACKUP_REMOTE_USER in .env}"
: "${BACKUP_REMOTE_HDD_MOUNT_PATH:?Set BACKUP_REMOTE_HDD_MOUNT_PATH in .env}"
: "${BACKUP_REMOTE_REPOSITORY_PATH:?Set BACKUP_REMOTE_REPOSITORY_PATH in .env}"
: "${RESTIC_PASSWORD_FILE:?Set RESTIC_PASSWORD_FILE in .env}"
: "${BACKUP_STAGING_DIR:?Set BACKUP_STAGING_DIR in .env}"
[[ "$BACKUP_REMOTE_REPOSITORY_PATH" == "$BACKUP_REMOTE_HDD_MOUNT_PATH/"* ]] || { echo "Remote repository path must be inside the remote HDD mount." >&2; exit 1; }

mountpoint -q "$HDD_MOUNT_PATH" || { echo "Primary HDD is not mounted at $HDD_MOUNT_PATH." >&2; exit 1; }
[[ "$NEXTCLOUD_DATA_PATH" == "$HDD_MOUNT_PATH/"* ]] || { echo "NEXTCLOUD_DATA_PATH must be inside HDD_MOUNT_PATH." >&2; exit 1; }
[[ -d "$NEXTCLOUD_DATA_PATH" ]] || { echo "Create the Nextcloud data directory first: $NEXTCLOUD_DATA_PATH" >&2; exit 1; }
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
tar -tzf "$restore_stage/config.tar.gz" >/dev/null
restic dump "$snapshot" "$NEXTCLOUD_DATA_PATH/.ocdata" >/dev/null

echo "WARNING: This replaces the live Nextcloud database, config and user data with snapshot $snapshot."
read -r -p "Type RESTORE to continue: " answer
[[ "$answer" == RESTORE ]] || { echo "Cancelled."; exit 1; }

docker compose up -d db redis
until docker compose exec -T db pg_isready -U "$POSTGRES_USER" -d postgres; do sleep 2; done
docker compose exec -T db pg_restore --list < "$restore_stage/database.dump" >/dev/null
docker compose stop cron app
restic restore "$snapshot" --target / --include "$NEXTCLOUD_DATA_PATH" --delete
docker compose run --rm --no-deps -T --entrypoint tar app -C /var/www/html -xzf - < "$restore_stage/config.tar.gz"
docker compose exec -T db dropdb -U "$POSTGRES_USER" --if-exists --force --maintenance-db=postgres "$POSTGRES_DB"
docker compose exec -T db createdb -U "$POSTGRES_USER" --maintenance-db=postgres -O "$POSTGRES_USER" "$POSTGRES_DB"
docker compose exec -T -i db pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner < "$restore_stage/database.dump"
docker compose start app cron
"$PWD/scripts/healthcheck.sh"
echo "Restore completed. Review the Nextcloud logs and verify representative files."
