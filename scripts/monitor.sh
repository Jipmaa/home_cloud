#!/usr/bin/env bash
set -uo pipefail

[[ "$EUID" -eq 0 ]] || { echo "Run this script with sudo." >&2; exit 1; }
PROJECT_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$PROJECT_ROOT/scripts/lib/common.sh"

storage_state=error
docker_state=error
services_json='{}'
tailscale_state=unavailable
peer_counts='{}'
https_status=000
disk_free_gib=0
memory_available_mib=0
load_1m=0
temperature_c=null
request_counts='{}'
backup_timer=unknown

if load_project_env >/dev/null 2>&1 && validate_main_env >/dev/null 2>&1; then
  if validate_primary_storage yes >/dev/null 2>&1; then storage_state=ok; fi
  if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
    docker_state=ok
    services_json="$(docker compose ps --format json 2>/dev/null | python3 -c '
import json,sys
rows=[]
for line in sys.stdin:
    try:
        value=json.loads(line)
        rows.extend(value if isinstance(value, list) else [value])
    except json.JSONDecodeError: pass
states={"total":len(rows),"running":0,"healthy":0,"unhealthy":0,"stopped":0}
for row in rows:
    state=str(row.get("State", "unknown")).lower()
    health=str(row.get("Health", "")).lower()
    if state == "running": states["running"] += 1
    else: states["stopped"] += 1
    if health == "healthy": states["healthy"] += 1
    elif health == "unhealthy": states["unhealthy"] += 1
print(json.dumps(states, separators=(",", ":")))
' 2>/dev/null)"
    [[ -n "$services_json" ]] || services_json='{}'
    request_counts="$(docker compose logs --since=15m --no-color app 2>/dev/null | python3 -c '
import collections,re,sys
c=collections.Counter()
for line in sys.stdin:
    m=re.search(r"HTTP/[0-9.]+\"\s+(\d{3})\s", line)
    if m: c[m.group(1)[0]+"xx"] += 1
print(__import__("json").dumps(dict(sorted(c.items())), separators=(",", ":")))
' 2>/dev/null)"
    [[ -n "$request_counts" ]] || request_counts='{}'
  fi
  if command -v tailscale >/dev/null && systemctl is-active --quiet tailscaled; then
    tailscale_state=running
    peer_counts="$(tailscale status --json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: print("{}"); raise SystemExit
p=d.get("Peer", {})
print(json.dumps({"known":len(p),"online":sum(1 for x in p.values() if x.get("Online"))}, separators=(",", ":")))
' 2>/dev/null)"
    [[ -n "$peer_counts" ]] || peer_counts='{}'
    [[ "$peer_counts" != '{}' ]] || tailscale_state=unavailable
  fi
  if systemctl is-enabled --quiet nextcloud-remote-backup.timer 2>/dev/null && systemctl is-active --quiet nextcloud-remote-backup.timer 2>/dev/null; then
    backup_timer=active
  else
    backup_timer=inactive
  fi
  https_status="$(curl -sS -o /dev/null --connect-timeout 5 --max-time 10 -w '%{http_code}' "https://${NEXTCLOUD_TRUSTED_DOMAINS}/status.php" 2>/dev/null || true)"
  [[ "$https_status" =~ ^[0-9]{3}$ ]] || https_status=000
  disk_free_gib="$(df -Pk -- "$NEXTCLOUD_DATA_PATH" 2>/dev/null | awk 'NR==2 {printf "%d", $4/1048576}')"
  [[ "$disk_free_gib" =~ ^[0-9]+$ ]] || disk_free_gib=0
fi

memory_available_mib="$(awk '/MemAvailable:/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null)"
[[ "$memory_available_mib" =~ ^[0-9]+$ ]] || memory_available_mib=0
load_1m="$(awk '{print $1}' /proc/loadavg 2>/dev/null)"
[[ "$load_1m" =~ ^[0-9]+([.][0-9]+)?$ ]] || load_1m=0
if command -v vcgencmd >/dev/null 2>&1; then
  temp_raw="$(vcgencmd measure_temp 2>/dev/null | sed -n 's/^temp=\([0-9.]*\).*/\1/p')"
  [[ "$temp_raw" =~ ^[0-9]+([.][0-9]+)?$ ]] && temperature_c="$temp_raw"
fi

export storage_state docker_state services_json tailscale_state peer_counts https_status disk_free_gib memory_available_mib load_1m temperature_c request_counts backup_timer
python3 - <<'PY'
import datetime, json, os
try: services=json.loads(os.environ["services_json"])
except Exception: services={}
try: peers=json.loads(os.environ["peer_counts"])
except Exception: peers={}
try: requests=json.loads(os.environ["request_counts"])
except Exception: requests={}
checks={
    "storage": os.environ["storage_state"],
    "docker": os.environ["docker_state"],
    "https": "ok" if os.environ["https_status"] == "200" else "error",
    "tailscale": os.environ["tailscale_state"],
}
ok=all(v == "ok" for k,v in checks.items() if k != "tailscale")
if os.environ["tailscale_state"] != "running": ok=False
if services.get("total", 0) != 4 or services.get("unhealthy", 0) or services.get("stopped", 0): ok=False
if os.environ["backup_timer"] != "active": ok=False
print(json.dumps({
    "timestamp": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
    "status": "ok" if ok else "degraded",
    "checks": checks,
    "services": services,
    "tailscale_peers": peers,
    "http_requests_last_15m_by_status_class": requests,
    "backup_timer": os.environ["backup_timer"],
    "https_status": os.environ["https_status"],
    "data_free_gib": int(os.environ["disk_free_gib"]),
    "memory_available_mib": int(os.environ["memory_available_mib"]),
    "load_1m": float(os.environ["load_1m"]),
    "temperature_c": None if os.environ["temperature_c"] == "null" else float(os.environ["temperature_c"]),
}, separators=(",", ":")))
PY
