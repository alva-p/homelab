#!/bin/bash
# Weekly snapshot with rsync --link-dest: every week looks like a full copy,
# but unchanged files are hardlinks to the previous week. Keeps the newest 9 (~2 months).
# What gets copied is the box's own list, in /etc/homelab/backup.conf (example: host/backup.conf.example).
set -euo pipefail
B=${BACKUP_DIR:-/data/backups} DATA_MOUNT=${DATA_MOUNT:-/data} KEEP=9
# defaults; backup.conf overrides them. SOURCES: "<source dir> <snapshot subdir> [rsync excludes...]"
SOURCES=(
  "/data/uploads uploads"
  "/home home --exclude=node_modules --exclude=.cache --exclude=.local/share/Trash"
  "/etc etc"
  "/opt opt"
)
SKIP_VOLUMES='*postgres*|*wazuh-indexer*|*prometheus*'  # volume names, | between patterns: live databases (dumped below) and data that can be rebuilt
conf=${BACKUP_CONF:-/etc/homelab/backup.conf}
# shellcheck source=/dev/null
[ ! -f "$conf" ] || . "$conf"
mountpoint -q "$DATA_MOUNT"  # abort if the data disk is not mounted, instead of filling the root disk
shopt -s nullglob extglob  # extglob: SKIP_VOLUMES is matched as @(a|b|c)
mkdir -p "$B"
D="$B/$(date +%G-W%V)"
PREV=""
for s in "$B"/[0-9][0-9][0-9][0-9]-W[0-9][0-9]; do [ "$s" != "$D" ] && PREV=$s; done  # glob is sorted: last = newest
mkdir -p "$D"
: > "$D/.sources"  # "<subdir> <source dir>" per line: restore-test compares each file with its source
rm -f "$D/.ok"  # a re-run this week rewrites the snapshot: not finished until the end again

sync_dir() { # sync_dir <source> <subdir> [rsync excludes...]
  local src=$1 sub=$2; shift 2
  local ld=(); [ -n "$PREV" ] && ld=(--link-dest="$PREV/$sub")
  mkdir -p "$D/$sub"
  printf '%s %s\n' "$sub" "$src" >> "$D/.sources"
  rsync -aHAX --numeric-ids --delete "${ld[@]}" "$@" "$src/" "$D/$sub/" || [ $? -eq 24 ]  # 24 = files vanished mid-copy
}

for src in "${SOURCES[@]}"; do
  read -ra args <<<"$src"
  sync_dir "${args[@]}"
done

# Docker volumes, except live databases (dumped below) and data that can be rebuilt.
for v in $(docker volume ls -q); do
  # shellcheck disable=SC2254  # the pattern list comes from the config on purpose
  case $v in @($SKIP_VOLUMES)) continue ;; esac
  p=$(docker volume inspect -f '{{.Mountpoint}}' "$v")
  if [ -d "$p" ]; then sync_dir "$p" "docker-volumes/$v"; fi
done

# Postgres goes through pg_dump: copying the files of a running database is not a backup.
mkdir -p "$D/pg"
docker exec ecotoken-develop-postgres-1 pg_dump -U ecotoken ecotoken | gzip > "$D/pg/ecotoken.sql.gz.tmp"
mv "$D/pg/ecotoken.sql.gz.tmp" "$D/pg/ecotoken.sql.gz"
touch "$D/.ok"  # marker: this snapshot finished

# Rotation counts only finished snapshots (.ok): weeks of failed runs must not push the good ones out.
ok=("$B"/[0-9][0-9][0-9][0-9]-W[0-9][0-9]/.ok)
if [ ${#ok[@]} -gt "$KEEP" ]; then
  oldest_kept=$(dirname "${ok[-KEEP]}")
  for s in "$B"/[0-9][0-9][0-9][0-9]-W[0-9][0-9]; do if [[ $s < $oldest_kept ]]; then rm -rf "$s"; fi; done
fi
