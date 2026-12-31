#!/usr/bin/env bash
# Weekly proof that the Postgres dump restores: loads the newest snapshot's dump into a throwaway
# container (no network, removed afterwards) and checks it has tables and rows. Prints how long
# it took: that is the restore time to quote. Exits 1 on any problem, so OnFailure alerts.
#   pg-restore-test [dump.sql.gz]   default: newest /data/backups/<week>/pg/ecotoken.sql.gz
set -euo pipefail
# shortcut: one major version for every dump; set PG_IMAGE to the live database's major when it changes
PG_IMAGE=${PG_IMAGE:-postgres:16-alpine} PG_OWNER=${PG_OWNER:-ecotoken}  # owner in the dump's ALTER ... OWNER TO
shopt -s nullglob
dumps=("${BACKUP_DIR:-/data/backups}"/[0-9][0-9][0-9][0-9]-W[0-9][0-9]/pg/ecotoken.sql.gz)
dump=${1:-${dumps[-1]:-}}
[ -s "$dump" ] || { echo "no dump to restore (${dump:-none found})" >&2; exit 1; }
gzip -t "$dump"

name=pg-restore-test-$$
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
start=$SECONDS
docker run -d --name "$name" --network none -e POSTGRES_PASSWORD=x "$PG_IMAGE" >/dev/null
# over TCP: the image's init runs a temporary server on the socket only, then restarts
until docker exec "$name" pg_isready -q -h 127.0.0.1 -U postgres 2>/dev/null; do
  [ $((SECONDS - start)) -lt 60 ] || { echo "throwaway postgres did not start" >&2; exit 1; }
  sleep 1
done
docker exec "$name" psql -q -U postgres -c "create role \"$PG_OWNER\"" >/dev/null

# ON_ERROR_STOP: a dump that half-restores must fail, not print errors and exit 0
gunzip -c "$dump" | docker exec -i "$name" psql -q -v ON_ERROR_STOP=1 -U postgres >/dev/null
docker exec "$name" psql -q -U postgres -c analyze  # n_live_tup is only filled in after stats
read -r tables rows < <(docker exec "$name" psql -tA -F' ' -U postgres -c \
  "select count(*), coalesce(sum(n_live_tup), 0) from pg_stat_user_tables")
echo "$(basename "$(dirname "$(dirname "$dump")")"): restored $tables tables, $rows rows in $((SECONDS - start))s"
[ "$tables" -gt 0 ] && [ "$rows" -gt 0 ]
