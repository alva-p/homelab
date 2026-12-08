#!/usr/bin/env bash
# Daily Trivy scan of every image a running container uses, including images built on this host
# that never reach a registry. Prints a table and posts a summary to Discord when something is fixable.
set -euo pipefail
TRIVY=aquasec/trivy:0.77.0
report=""
for img in $(docker ps --format '{{.Image}}' | sort -u); do
  counts=$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache "$TRIVY" \
             image --quiet --ignore-unfixed --severity HIGH,CRITICAL --format json "$img" 2>/dev/null \
           | jq -r '[.Results[]?.Vulnerabilities[]?.Severity] | "\(map(select(. == "CRITICAL")) | length) \(map(select(. == "HIGH")) | length)"') || counts="? ?"
  read -r crit high <<<"$counts"
  printf '%-60s CRITICAL %-3s HIGH %s\n' "$img" "$crit" "$high"
  if [ "$crit" != 0 ] || [ "$high" != 0 ]; then report+="$img: CRITICAL $crit, HIGH $high"$'\n'; fi
done
if [ -n "$report" ] && [ -n "${DISCORD_WEBHOOK:-}" ]; then
  msg=$(printf '%sTrivy (fixable) on %s:\n%s' "${DISCORD_MENTION:+$DISCORD_MENTION }" "$(hostname)" "$report" | head -c 1900)
  jq -n --arg c "$msg" '{content: $c}' | curl -fsS -H 'Content-Type: application/json' -d @- "$DISCORD_WEBHOOK" >/dev/null
fi
