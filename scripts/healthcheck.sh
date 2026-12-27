#!/usr/bin/env bash
set -Eeuo pipefail
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can read the deployment environment and inspect Docker." >&2; exit 1; }

cd "$(dirname "$(readlink -f "$0")")/.."
[[ -r .env ]] || { echo "Missing .env." >&2; exit 1; }
set -a; source .env; set +a
: "${HDD_MOUNT_PATH:?Set HDD_MOUNT_PATH in .env}"
: "${NEXTCLOUD_DATA_PATH:?Set NEXTCLOUD_DATA_PATH in .env}"
mountpoint -q "$HDD_MOUNT_PATH" || { echo "FAIL: expected HDD is not mounted at $HDD_MOUNT_PATH." >&2; exit 1; }
[[ "$NEXTCLOUD_DATA_PATH" == "$HDD_MOUNT_PATH/"* ]] || { echo "FAIL: NEXTCLOUD_DATA_PATH must be inside HDD_MOUNT_PATH." >&2; exit 1; }
ready=0
for attempt in $(seq 1 120); do
  ready=1
  for service in db redis app; do
    id=$(docker compose ps -q "$service")
    if [[ -z "$id" ]]; then ready=0; continue; fi
    state=$(docker inspect --format '{{.State.Status}}' "$id")
    health=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' "$id")
    printf '%-8s state=%s health=%s\n' "$service" "$state" "$health"
    [[ "$state" == running && "$health" == healthy ]] || ready=0
  done
  cron_id=$(docker compose ps -q cron)
  if [[ -z "$cron_id" ]]; then
    ready=0
  else
    cron_state=$(docker inspect --format '{{.State.Status}}' "$cron_id")
    printf '%-8s state=%s health=not-configured\n' cron "$cron_state"
    [[ "$cron_state" == running ]] || ready=0
  fi
  (( ready )) && break
  sleep 5
done
(( ready )) || { echo "Timed out waiting for healthy containers." >&2; exit 1; }
docker compose exec -T db pg_isready -U "$(docker compose exec -T db printenv POSTGRES_USER)" -d "$(docker compose exec -T db printenv POSTGRES_DB)"
docker compose exec -T redis sh -c 'REDISCLI_AUTH="$REDIS_HOST_PASSWORD" redis-cli ping | grep -q PONG'
docker compose exec -T -u www-data app php occ status
echo "All service checks passed."
