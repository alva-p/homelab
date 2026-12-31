#!/usr/bin/env bash
# shellcheck disable=SC2016  # fakes are written with literal $vars
# weekly-backup -> restore-test with a backup.conf, fake docker and mountpoint, real rsync:
# the configured sources land in the snapshot, skipped volumes don't, restore-test passes and catches a bad copy.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/src/photos/2026" "$W/src/notes" "$W/vol/keep" "$W/vol/db"
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; exit 1; fi; }
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
fake mountpoint 'exit 0'
fake docker 'case "$1 $2" in
  "volume ls") printf "app_keep\napp_postgres_data\n" ;;
  "volume inspect") case ${@: -1} in app_keep) echo "'"$W"'/vol/keep" ;; *) echo "'"$W"'/vol/db" ;; esac ;;
  exec*) echo "-- dump" ;;
esac'
echo a > "$W/src/photos/2026/a.jpg"; echo b > "$W/src/notes/b.txt"; echo c > "$W/src/notes/skip.tmp"
echo v > "$W/vol/keep/data"; echo db > "$W/vol/db/pgdata"
cat > "$W/backup.conf" <<CONF
SOURCES=("$W/src/photos photos" "$W/src/notes notes --exclude=*.tmp")
SKIP_VOLUMES='*postgres*|*prometheus*'
CONF
export PATH="$W/bin:$PATH" BACKUP_DIR="$W/backups" BACKUP_CONF="$W/backup.conf" SKIP_PG=1

bash "$HERE/weekly-backup.sh"
snap=$(echo "$W"/backups/*-W*)
check "backup: configured sources copied, excludes applied" \
  "$(cd "$snap" && find photos notes -type f | sort | tr '\n' ' ')" "notes/b.txt photos/2026/a.jpg "
check "backup: volume kept, database volume skipped" "$(ls "$snap/docker-volumes")" app_keep
check "backup: finished and mapped" "$(test -f "$snap/.ok" && grep -c . "$snap/.sources")" 3
check "backup: dump written" "$(gunzip -c "$snap/pg/ecotoken.sql.gz")" "-- dump"

out=$(bash "$HERE/restore-test.sh")
check "restore: every file compared with its configured source" "$(grep -c 'restored 3 files, 0 differ' <<<"$out")" 1
echo corrupted > "$snap/notes/b.txt"; touch -r "$snap/.ok" "$snap/notes/b.txt"; touch -d '-1 hour' "$W/src/notes/b.txt"
if out=$(bash "$HERE/restore-test.sh" 2>&1); then r=pass; else r=fail; fi
check "restore: a copy that differs fails, naming it" "$r $(grep -c 'MISMATCH: notes/b.txt' <<<"$out")" "fail 1"
echo "all ok"
