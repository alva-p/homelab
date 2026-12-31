#!/usr/bin/env bash
# Daily: a backup can "succeed" and still be useless. Alerts when the newest file of each series is
# older than expected, or under half the size of the one before it, or when /data is not mounted.
set -euo pipefail
shopt -s nullglob
# series: glob, max age in hours
series=(
  "/data/backups/20[0-9][0-9]-W[0-9][0-9]/pg/ecotoken.sql.gz 194"  # weekly-backup's pg_dump
  "/data/backups/app/app-*.sqlite3 26"                             # example: an app's nightly dump
)
conf=${BACKUP_CONF:-/etc/homelab/backup.conf}  # the box's own series, as BACKUP_SERIES (see host/backup.conf.example)
# shellcheck source=/dev/null
[ ! -f "$conf" ] || . "$conf"
[ -z "${BACKUP_SERIES:-}" ] || mapfile -t series <<<"$BACKUP_SERIES"
problems=""
mountpoint -q /data || problems+="❌ **/data no está montado**: los backups no tienen dónde escribir."$'\n'
for s in "${series[@]}"; do
  read -r glob maxh <<<"$s"
  mapfile -t files < <(compgen -G "$glob")
  if [ ${#files[@]} -eq 0 ]; then problems+="❌ No hay ningún backup en \`$glob\`"$'\n'; continue; fi
  # newest first, by modification time
  mapfile -t files < <(stat -c '%Y %n' "${files[@]}" | sort -rn | cut -d' ' -f2-)
  newest=${files[0]} prev=${files[1]:-}
  age=$(( ($(date +%s) - $(stat -c %Y "$newest")) / 3600 ))
  [ "$age" -le "$maxh" ] || problems+="⏰ \`$newest\` tiene ${age} h (máximo ${maxh} h): el backup dejó de correr"$'\n'
  if [ -n "$prev" ]; then
    n=$(stat -c %s "$newest") p=$(stat -c %s "$prev")
    [ $((n * 2)) -ge "$p" ] || problems+="📉 \`$newest\` pesa $(numfmt --to=iec "$n"), el anterior $(numfmt --to=iec "$p"): bajó más de la mitad"$'\n'
  fi
done
[ -n "$problems" ] || { echo "backups OK"; exit 0; }
printf '%s' "$problems" | discord-notify red "💾 Backups con problemas"
