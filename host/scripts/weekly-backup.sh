#!/bin/bash
# Weekly snapshot with rsync --link-dest: every week looks like a full copy,
# but unchanged files are hardlinks to the previous week. Keeps the newest 9 (~2 months).
set -euo pipefail
B=/data/backups KEEP=9
mountpoint -q /data  # abort if the data disk is not mounted, instead of filling the root disk
shopt -s nullglob
mkdir -p "$B"
D="$B/$(date +%G-W%V)"
PREV=""
for s in "$B"/[0-9][0-9][0-9][0-9]-W[0-9][0-9]; do [ "$s" != "$D" ] && PREV=$s; done  # glob is sorted: last = newest
mkdir -p "$D"
rm -f "$D/.ok"  # a re-run this week rewrites the snapshot: not finished until the end again

sync_dir() { # sync_dir <source> <subdir> [rsync excludes...]
  local src=$1 sub=$2; shift 2
  local ld=(); [ -n "$PREV" ] && ld=(--link-dest="$PREV/$sub")
  mkdir -p "$D/$sub"
  rsync -aHAX --numeric-ids --delete "${ld[@]}" "$@" "$src/" "$D/$sub/" || [ $? -eq 24 ]  # 24 = files vanished mid-copy
}

sync_dir /data/uploads uploads
sync_dir /home home --exclude=node_modules --exclude=.cache --exclude=.local/share/Trash
sync_dir /etc etc
sync_dir /opt opt

# Docker volumes, except live databases (dumped below) and data that can be rebuilt.
for v in $(docker volume ls -q); do
  case $v in *postgres*|*wazuh-indexer*|*prometheus*) continue ;; esac
  p=$(docker volume inspect -f '{{.Mountpoint}}' "$v")
  [ -d "$p" ] && sync_dir "$p" "docker-volumes/$v"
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
