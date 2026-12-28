#!/usr/bin/env bash
set -Eeuo pipefail
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can read the deployment environment and inspect Docker." >&2; exit 1; }

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env
validate_primary_storage yes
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
data_free_kb=$(df -Pk -- "$NEXTCLOUD_DATA_PATH" | awk 'NR==2 {print $4}')
minimum_data_free_kb=$((NEXTCLOUD_MIN_FREE_GIB * 1024 * 1024))
[[ "$data_free_kb" =~ ^[0-9]+$ ]] || { echo "Could not read free space on the Nextcloud HDD." >&2; exit 1; }
printf 'Nextcloud HDD free: %s KiB (minimum %s KiB)\n' "$data_free_kb" "$minimum_data_free_kb"
(( data_free_kb >= minimum_data_free_kb )) || { echo "Nextcloud HDD is below the configured free-space threshold." >&2; exit 1; }
curl -fsS --connect-timeout 5 --max-time 15 "https://${NEXTCLOUD_TRUSTED_DOMAINS}/status.php" \
  | grep -q '"installed":true' || { echo "Tailscale Serve HTTPS endpoint is not healthy." >&2; exit 1; }
echo "All service checks passed."
