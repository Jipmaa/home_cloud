#!/usr/bin/env bash
set -uo pipefail

[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo." >&2; exit 1; }
PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"

emit_unavailable() {
  SUMMARY_DAY="${summary_day:-unknown}" python3 -c 'import datetime,json,os; print(json.dumps({"generated_at":datetime.datetime.now().astimezone().isoformat(timespec="seconds"),"day":os.environ["SUMMARY_DAY"],"status":"unavailable","events":[]},separators=(",",":")))'
}

if ! load_project_env >/dev/null 2>&1 || ! validate_main_env >/dev/null 2>&1; then
  emit_unavailable
  exit 0
fi
summary_day="$(TZ=Europe/Paris date -d 'yesterday' +%F 2>/dev/null || true)"
start_epoch="$(TZ=Europe/Paris date -d 'yesterday 00:00:00' +%s 2>/dev/null || true)"
end_epoch="$(TZ=Europe/Paris date -d 'today 00:00:00' +%s 2>/dev/null || true)"
prefix="$(docker compose exec -T -u www-data app php occ config:system:get dbtableprefix 2>/dev/null)"
if [[ ! "$prefix" =~ ^[A-Za-z0-9_]+$ || ! "$start_epoch" =~ ^[0-9]+$ || ! "$end_epoch" =~ ^[0-9]+$ ]]; then
  emit_unavailable
  exit 0
fi

sql="SELECT a.type, COALESCE(m.mimetype, 'unknown'), COUNT(DISTINCT a.object_id) FROM ${prefix}activity a LEFT JOIN ${prefix}filecache f ON f.fileid::text = a.object_id::text LEFT JOIN ${prefix}mimetypes m ON m.id = f.mimetype WHERE a.timestamp >= ${start_epoch} AND a.timestamp < ${end_epoch} AND a.object_type = 'files' AND a.type IN ('file_created','file_changed') AND COALESCE(m.mimetype, '') <> 'httpd/unix-directory' GROUP BY a.type, m.mimetype ORDER BY a.type, m.mimetype;"
rows="$(docker compose exec -T db sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" psql -X -A -t -F "$(printf "\\t")" -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$1"' sh "$sql" 2>/dev/null)"
query_status=$?
if (( query_status != 0 )); then
  emit_unavailable
  exit 0
fi
export summary_day rows
python3 - <<'PY'
import datetime,json,os
events=[]
for line in os.environ.get("rows", "").splitlines():
    fields=line.split("\t")
    if len(fields) != 3 or fields[0] not in {"file_created", "file_changed"}:
        continue
    try: count=int(fields[2])
    except ValueError: continue
    # Only an activity type, MIME category and aggregate count enter the journal.
    events.append({"activity":fields[0], "mime":fields[1][:100], "files":count})
print(json.dumps({"generated_at":datetime.datetime.now().astimezone().isoformat(timespec="seconds"),"day":os.environ["summary_day"],"status":"ok","events":events},separators=(",",":")))
PY
