#!/usr/bin/env bash
# Posts an embed to the homelab Discord channel; the body comes from stdin. Every alert script uses this.
#   echo "texto" | discord-notify <red|orange|green|blue> "<título>"
# DISCORD_WEBHOOK / DISCORD_MENTION come from the environment (systemd EnvironmentFile) or, when
# called from PAM or smartd, are read from /etc/homelab/alerts.env. Without a webhook it only prints.
set -euo pipefail
env_file=/etc/homelab/alerts.env
# parsed, not sourced: the <@id> mention would be a redirect for bash
getvar() { sed -n "s/^$1=//p" "$env_file" 2>/dev/null | tail -1 | sed 's/^"\(.*\)"$/\1/' || true; }
[ -n "${DISCORD_WEBHOOK:-}" ] || DISCORD_WEBHOOK=$(getvar DISCORD_WEBHOOK)
[ -n "${DISCORD_MENTION:-}" ] || DISCORD_MENTION=$(getvar DISCORD_MENTION)
case ${1:?usage: discord-notify <color> <title>} in
  red) color=15158332 ;; orange) color=15105570 ;; green) color=3066993 ;; *) color=3447003 ;;
esac
title=${2:?usage: discord-notify <color> <title>}
desc=$(head -c 3900)  # embed description limit is 4096
printf '%s\n%s\n' "$title" "$desc"
if [ -z "$DISCORD_WEBHOOK" ]; then echo "DISCORD_WEBHOOK not set: not sent" >&2; exit 1; fi  # fail loudly: a silent alert is how the webhook stayed commented out
jq -n --arg m "$DISCORD_MENTION" --arg t "${title:0:250}" --arg d "$desc" --argjson c "$color" \
      --arg ts "$(date -u +%FT%TZ)" --arg h "$(hostname)" \
  '{content: $m, embeds: [{title: $t, description: $d, color: $c, timestamp: $ts, footer: {text: $h}}]}' \
  | curl -fsS --max-time 15 --retry 4 --retry-all-errors --retry-delay 10 -H 'Content-Type: application/json' -d @- "$DISCORD_WEBHOOK" >/dev/null
