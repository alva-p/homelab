#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# Every 5 min: alerts when a container turns unhealthy, is stuck restarting, or restarted since the last
# check, or stopped with an error; and says when an unhealthy one recovers. A recreated container (deploy) starts at count 0: no alert.
set -euo pipefail
dir=${HOMELAB_STATE:-/var/lib/homelab-alerts}; mkdir -p "$dir"
mapfile -t ids < <(docker ps -aq)
[ ${#ids[@]} -gt 0 ] || exit 0
# name restarts health(or -) status exitcode
now=$(docker inspect -f '{{slice .Name 1}} {{.RestartCount}} {{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}} {{.State.Status}} {{.State.ExitCode}}' "${ids[@]}" | sort)
if [ -f "$dir/containers" ]; then
  msgs=$(awk 'FILENAME == ARGV[1] { r[$1]=$2; h[$1]=$3; st[$1]=$4; next }
    $3 == "unhealthy" && h[$1] != "unhealthy" { print "🔴 **" $1 "** pasó a *unhealthy*" }
    h[$1] == "unhealthy" && $3 == "healthy"   { print "🟢 **" $1 "** se recuperó (healthy)" }
    ($1 in r) && $2 > r[$1] { print "🔁 **" $1 "** se reinició " $2-r[$1] " vez/veces (total " $2 ")" }
    $4 == "restarting" { print "♻️ **" $1 "** está en loop de reinicio" }
    st[$1] == "running" && $4 == "exited" && $5 != 0 { print "⛔ **" $1 "** se detuvo con error (exit " $5 ")" }' "$dir/containers" - <<<"$now")
else msgs=""; fi
if [ -n "$msgs" ]; then
  color=orange; grep -q '🟢' <<<"$msgs" && ! grep -qv '🟢' <<<"$msgs" && color=green
  printf '%s\n\nLogs: `docker logs --tail 50 <nombre>`' "$msgs" | discord-notify "$color" "🐳 Contenedores"
fi
printf '%s\n' "$now" > "$dir/containers"  # only once posted: if Discord failed, the next run re-alerts
