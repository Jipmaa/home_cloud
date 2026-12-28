#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"
load_project_env
validate_main_env

case "${1:-}" in
  "") validate_primary_storage no ;;
  --require-marker) validate_primary_storage yes ;;
  *) echo "Usage: $0 [--require-marker]" >&2; exit 2 ;;
esac
