#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env

if [[ "${1:-}" == --backup ]]; then
  validate_backup_env
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--backup]" >&2
  exit 2
fi

docker compose --env-file "$PROJECT_ROOT/.env" config --quiet

echo "Environment values and Linux paths passed validation."
