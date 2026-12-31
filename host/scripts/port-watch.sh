#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks are Discord markdown (inline code), not commands
# Every 10 min: alerts when a new port listens on a non-loopback address (a container published by
# mistake, a forgotten dev server). Ports seen once are remembered forever, so a restart doesn't re-alert.
set -euo pipefail
known=${HOMELAB_STATE:-/var/lib/homelab-alerts}/ports.known
mkdir -p "${known%/*}"
# "proto address:port process"; skips loopback, multicast, tailscaled (random port per restart)
# nmbd (binds every Docker bridge, so each new network would alert) and UDP ephemeral ports (client sockets, not services).
cur=$(ss -Htulnp | awk '{
    split($7, p, "\""); proc = p[2]; port = $5; sub(/.*:/, "", port)
    if ($5 ~ /^(127\.|\[::1\]|\[::ffff:127\.|22[4-9]\.|23[0-9]\.)/ || proc == "tailscaled" || proc == "nmbd") next
    if ($1 == "udp" && port + 0 >= 32768) next
    print $1, $5, proc }' | sort -u)
if [ ! -f "$known" ]; then printf '%s\n' "$cur" > "$known"; echo "baseline: $(wc -l < "$known") ports"; exit 0; fi
new=$(comm -13 "$known" <(printf '%s\n' "$cur"))
[ -n "$new" ] || exit 0
printf 'Puertos que antes no estaban:\n```\n%s\n```\nSi es esperado, no hay que hacer nada: no vuelve a avisar.' "$new" \
  | discord-notify orange "🚪 Puerto nuevo escuchando"
sort -u "$known" <(printf '%s\n' "$new") -o "$known"  # only once posted: if Discord failed, the next run retries
