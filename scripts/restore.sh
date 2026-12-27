#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "$(readlink -f "$0")")/.."
[[ -r .env ]] || { echo "Missing .env." >&2; exit 1; }
set -a; source .env; set +a
: "${BACKUP_DIR:?Set BACKUP_DIR in .env}"
: "${HDD_MOUNT_PATH:?Set HDD_MOUNT_PATH in .env}"
: "${NEXTCLOUD_DATA_PATH:?Set NEXTCLOUD_DATA_PATH in .env}"
backup=${1:-}
[[ -n "$backup" && -d "$backup" ]] || { echo "Usage: $0 $BACKUP_DIR/YYYYMMDDTHHMMSSZ" >&2; exit 2; }
for file in database.dump config.tar.gz data.tar.gz SHA256SUMS; do
  [[ -f "$backup/$file" ]] || { echo "Missing backup file: $backup/$file" >&2; exit 1; }
done
(cd "$backup" && sha256sum --check SHA256SUMS)
mountpoint -q "$HDD_MOUNT_PATH" || { echo "Refusing restore: expected HDD mount is not mounted at $HDD_MOUNT_PATH." >&2; exit 1; }
[[ -d "$NEXTCLOUD_DATA_PATH" ]] || { echo "Create the Nextcloud data directory first: $NEXTCLOUD_DATA_PATH" >&2; exit 1; }
echo "WARNING: This replaces the current Nextcloud database, config and user data."
read -r -p "Type RESTORE to continue: " answer
[[ "$answer" == RESTORE ]] || { echo "Cancelled."; exit 1; }

docker compose stop cron app
docker compose up -d db redis
until docker compose exec -T db pg_isready -U "$POSTGRES_USER" -d postgres; do sleep 2; done
tar --numeric-owner --xattrs -C "$NEXTCLOUD_DATA_PATH" -xzf "$backup/data.tar.gz"
docker compose run --rm --no-deps -T --entrypoint tar app -C /var/www/html -xzf - < "$backup/config.tar.gz"
docker compose exec -T db dropdb -U "$POSTGRES_USER" --if-exists --force --maintenance-db=postgres "$POSTGRES_DB"
docker compose exec -T db createdb -U "$POSTGRES_USER" --maintenance-db=postgres -O "$POSTGRES_USER" "$POSTGRES_DB"
docker compose exec -T -i db pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner < "$backup/database.dump"
docker compose start app cron
"$PWD/scripts/healthcheck.sh"
echo "Restore completed. Review the Nextcloud logs and sign in to confirm the instance."
