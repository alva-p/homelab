#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# Daily Trivy scan of every image a running container uses, including images built on this host
# that never reach a registry. Prints a table; on Discord it posts only what got worse since the
# last run, plus the full table on Mondays (or on the first run), so the daily message isn't the same wall.
set -euo pipefail
TRIVY=aquasec/trivy:0.77.0
state=${HOMELAB_STATE:-/var/lib/homelab-alerts}/trivy.tsv
mkdir -p "${state%/*}"
report="" failed=""
for img in $(docker ps --format '{{.Image}}' | sort -u); do
  counts=$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache "$TRIVY" \
             image --quiet --ignore-unfixed --severity HIGH,CRITICAL --format json "$img" 2>/dev/null \
           | jq -r '[.Results[]?.Vulnerabilities[]?.Severity] | "\(map(select(. == "CRITICAL")) | length) \(map(select(. == "HIGH")) | length)"') \
           || { counts="? ?"; failed+="$img "; }
  read -r crit high <<<"$counts"
  printf '%-60s CRITICAL %-3s HIGH %s\n' "$img" "$crit" "$high"
  if [ "$crit" != 0 ] || [ "$high" != 0 ]; then report+="$crit $high ${img#ghcr.io/}"$'\n'; fi
done
report=$(sort -k1,1nr -k2,2nr <<<"${report%$'\n'}")

if [ "$(date +%u)" = 1 ] || [ ! -f "$state" ]; then
  # Full table, worst first. 36 columns so it doesn't wrap on a phone.
  body=$(awk 'BEGIN { printf "%-36s %4s %4s\n", "IMAGEN", "CRIT", "HIGH" }
    NF { c+=$1; h+=$2; printf "%-36.36s %4s %4s\n", $3, $1, $2 }
    END { printf "%-36s %4s %4s\n", "TOTAL", c, h }' <<<"$report" | head -c 3500)
  title="🛡️ Trivy semanal: vulnerabilidades corregibles"
  color=$(awk '{c+=$1; h+=$2} END {print (c > 0 ? "red" : h > 0 ? "orange" : "green")}' <<<"$report")
else
  # Only images whose count went up (new images count from zero). Rows where the scan failed ("?") are skipped.
  body=$(awk 'FILENAME == ARGV[1] { oc[$3]=$1; oh[$3]=$2; next }
    $1 != "?" && ($1 > oc[$3]+0 || $2 > oh[$3]+0) {
      if (!n++) printf "%-28s %4s %-4s %4s\n", "IMAGEN", "CRIT", "", "HIGH"
      printf "%-28.28s %4s %-4s %4s %-5s\n", $3, $1, sprintf("%+d", $1-oc[$3]), $2, sprintf("%+d", $2-oh[$3])
      if ($1 > oc[$3]+0) red=1 }
    END { if (red) print "CRIT_UP" }' "$state" - <<<"$report" | head -c 3500)
  title="🛡️ Trivy: vulnerabilidades nuevas desde ayer"
  color=orange; if [[ $body == *CRIT_UP ]]; then color=red; body=${body%$'\n'CRIT_UP}; fi
fi
printf '%s\n' "$report" > "$state"
if [ -n "$body" ]; then
  printf '```\n%s\n```\nSolo HIGH/CRITICAL con fix disponible. Tabla completa: los lunes o `sudo image-scan`.' "$body" \
    | discord-notify "$color" "$title"
fi
# a scan that failed is not a clean image: fail the unit so OnFailure posts it
[ -z "$failed" ] || { echo "trivy failed on: $failed" >&2; exit 1; }
