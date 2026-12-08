#!/usr/bin/env bash
# Posts a failed unit and the log of its last run to Discord. Every timer's service points here:
#   OnFailure=notify-failure@%n.service
# so a backup or a deploy that breaks says so, instead of failing quietly in the journal.
#   notify-failure <unit>
# From /etc/homelab/alerts.env: DISCORD_WEBHOOK (without it, only logs) and optionally
# DISCORD_MENTION, e.g. <@your-user-id>, to get pinged.
set -euo pipefail
unit=${1:?usage: notify-failure <unit>}

# ponytail: one alert per unit per hour, so a 5-min timer stuck failing doesn't flood the channel.
# Ceiling: a different failure of the same unit within that hour is not sent (it is in the journal).
stamp=${RUNTIME_DIRECTORY:-/tmp}/$unit
if [ -n "$(find "$stamp" -mmin -60 2>/dev/null)" ]; then
  echo "$unit failed again, already alerted within the hour"
  exit 0
fi
touch "$stamp"

# the alert must go out even if the log can't be read (e.g. the unit has no run since boot)
run=$(systemctl show -p InvocationID --value "$unit" || true)
log=$( { [ -n "$run" ] && journalctl "_SYSTEMD_INVOCATION_ID=$run" -o cat -n 15 --no-pager; } | tail -c 1500 || true)
log=${log:-(no log for this run)}
# shellcheck disable=SC2016  # the backticks are a Discord code block, not a command
msg=$(printf '%s**%s** failed on %s\n```\n%s\n```' "${DISCORD_MENTION:+$DISCORD_MENTION }" "$unit" "$(hostname)" "$log")
echo "$msg"
if [ -z "${DISCORD_WEBHOOK:-}" ]; then
  echo "DISCORD_WEBHOOK is not set (/etc/homelab/alerts.env): alert NOT sent" >&2
  exit 0
fi
jq -n --arg c "$msg" '{content: $c}' \
  | curl -fsS -H 'Content-Type: application/json' -d @- "$DISCORD_WEBHOOK" >/dev/null
echo "sent to Discord"
