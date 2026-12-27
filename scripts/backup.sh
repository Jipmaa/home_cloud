#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can use the root SSH key and Docker." >&2; exit 1; }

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
: "${BACKUP_KEEP_LAST:?Set BACKUP_KEEP_LAST in .env}"
: "${BACKUP_KEEP_WITHIN:?Set BACKUP_KEEP_WITHIN in .env}"
[[ "$BACKUP_REMOTE_REPOSITORY_PATH" == "$BACKUP_REMOTE_HDD_MOUNT_PATH/"* ]] || { echo "Remote repository path must be inside the remote HDD mount." >&2; exit 1; }

mountpoint -q "$HDD_MOUNT_PATH" || { echo "Primary HDD is not mounted at $HDD_MOUNT_PATH." >&2; exit 1; }
[[ "$NEXTCLOUD_DATA_PATH" == "$HDD_MOUNT_PATH/"* ]] || { echo "NEXTCLOUD_DATA_PATH must be inside HDD_MOUNT_PATH." >&2; exit 1; }
[[ -f "$NEXTCLOUD_DATA_PATH/.ocdata" ]] || { echo "Nextcloud data marker not found at $NEXTCLOUD_DATA_PATH/.ocdata." >&2; exit 1; }
[[ -r "$RESTIC_PASSWORD_FILE" ]] || { echo "Restic password file is not readable: $RESTIC_PASSWORD_FILE" >&2; exit 1; }
command -v restic >/dev/null || { echo "restic is required on the Pi." >&2; exit 1; }
command -v ssh >/dev/null || { echo "OpenSSH client is required on the Pi." >&2; exit 1; }

exec 9>/run/lock/nextcloud-pi-backup.lock
flock -n 9 || { echo "Another backup operation is already running." >&2; exit 1; }

target="$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST"
repository="sftp:$BACKUP_REMOTE_USER@$BACKUP_REMOTE_HOST:$BACKUP_REMOTE_REPOSITORY_PATH"
printf -v quoted_mount '%q' "$BACKUP_REMOTE_HDD_MOUNT_PATH"
printf -v quoted_repo '%q' "$BACKUP_REMOTE_REPOSITORY_PATH"
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "$target" \
  "mountpoint -q -- $quoted_mount && test -d $quoted_repo && test -w $quoted_repo" \
  || { echo "Remote HDD/repository check failed. Verify Tailscale, SSH and the laptop mount." >&2; exit 1; }

export RESTIC_REPOSITORY="$repository"
export RESTIC_PASSWORD_FILE
restic snapshots --quiet || { echo "Restic repository is unavailable or not initialized." >&2; exit 1; }

mkdir -p "$BACKUP_STAGING_DIR"
chmod 700 "$BACKUP_STAGING_DIR"
rm -f -- "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz"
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
}
trap cleanup EXIT

docker compose stop cron
cron_stopped=1
docker compose exec -T -u www-data app php occ maintenance:mode --on
maintenance_enabled=1
docker compose exec -T db pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc > "$BACKUP_STAGING_DIR/database.dump"
docker compose exec -T app tar -C /var/www/html -czf - config > "$BACKUP_STAGING_DIR/config.tar.gz"
restic backup --tag nextcloud "$NEXTCLOUD_DATA_PATH" "$BACKUP_STAGING_DIR"
docker compose exec -T -u www-data app php occ maintenance:mode --off
maintenance_enabled=0
docker compose start cron
cron_stopped=0
trap - EXIT
rm -f -- "$BACKUP_STAGING_DIR/database.dump" "$BACKUP_STAGING_DIR/config.tar.gz"

restic forget --tag nextcloud --keep-last "$BACKUP_KEEP_LAST" --keep-within "$BACKUP_KEEP_WITHIN" --prune
echo "Encrypted remote Nextcloud backup completed and retention applied."
