#!/usr/bin/env bash
set -Eeuo pipefail
[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo so it can use the root SSH key and Docker." >&2; exit 1; }

cd "$(dirname "$(readlink -f "$0")")/.."
echo "Image tags are pinned in docker-compose.yml. Review supported Nextcloud releases and edit tags deliberately before running this script."
"$PWD/scripts/backup.sh"
docker compose pull
docker compose up -d --remove-orphans
"$PWD/scripts/healthcheck.sh"
echo "Update completed. Keep the backup until the new release has been verified."
