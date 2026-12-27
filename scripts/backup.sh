#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "$(readlink -f "$0")")/.."
[[ -r .env ]] || { echo "Missing .env; create it from .env.example first." >&2; exit 1; }
set -a
source .env
set +a
: "${BACKUP_DIR:?Set BACKUP_DIR in .env}"
: "${HDD_MOUNT_PATH:?Set HDD_MOUNT_PATH in .env}"
: "${NEXTCLOUD_DATA_PATH:?Set NEXTCLOUD_DATA_PATH in .env}"
mountpoint -q "$HDD_MOUNT_PATH" || { echo "Refusing backup: expected HDD mount is not mounted at $HDD_MOUNT_PATH." >&2; exit 1; }
[[ -d "$NEXTCLOUD_DATA_PATH" ]] || { echo "Data mount is not present: $NEXTCLOUD_DATA_PATH" >&2; exit 1; }
[[ -f "$NEXTCLOUD_DATA_PATH/.ocdata" ]] || { echo "Refusing backup: .ocdata missing from data mount (possible unmounted HDD)." >&2; exit 1; }
mkdir -p "$BACKUP_DIR"
stamp=$(date -u +%Y%m%dT%H%M%SZ)
dest="$BACKUP_DIR/$stamp"
mkdir -m 700 "$dest"
maintenance_enabled=0
cron_stopped=0
cleanup() {
  if (( maintenance_enabled )); then
    docker compose exec -T -u www-data app php occ maintenance:mode --off || echo "WARNING: could not disable maintenance mode." >&2
  fi
  if (( cron_stopped )); then
    docker compose start cron || echo "WARNING: could not restart the Nextcloud cron service." >&2
  fi
}
trap cleanup EXIT

docker compose stop cron
cron_stopped=1
docker compose exec -T -u www-data app php occ maintenance:mode --on
maintenance_enabled=1
docker compose exec -T db pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc > "$dest/database.dump"
docker compose exec -T app tar -C /var/www/html -czf - config > "$dest/config.tar.gz"
tar --numeric-owner --xattrs -C "$NEXTCLOUD_DATA_PATH" -czf "$dest/data.tar.gz" .
sha256sum "$dest"/* > "$dest/SHA256SUMS"
docker compose exec -T -u www-data app php occ maintenance:mode --off
maintenance_enabled=0
docker compose start cron
cron_stopped=0
trap - EXIT
echo "Backup created: $dest"
