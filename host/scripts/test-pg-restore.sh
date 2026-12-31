#!/usr/bin/env bash
# End-to-end check of pg-restore-test.sh: a real dump restores, a broken one fails.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'docker rm -f pgtest-src >/dev/null 2>&1 || true; rm -rf "$W"' EXIT
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected $3, got $2"; exit 1; fi; }

docker run -d --name pgtest-src -e POSTGRES_USER=ecotoken -e POSTGRES_PASSWORD=x postgres:16-alpine >/dev/null
until docker exec pgtest-src pg_isready -q -h 127.0.0.1 -U ecotoken 2>/dev/null; do sleep 1; done
docker exec pgtest-src psql -q -U ecotoken -c "create table users(id int); insert into users select generate_series(1, 50)"
docker exec pgtest-src pg_dump -U ecotoken ecotoken | gzip > "$W/good.sql.gz"

out=$(bash "$HERE/pg-restore-test.sh" "$W/good.sql.gz")
echo "     $out"
check "pg: real dump restores with its rows" "$(grep -c 'restored 1 tables, 50 rows' <<<"$out")" 1

{ gunzip -c "$W/good.sql.gz"; echo "insert into missing_table values (1);"; } | gzip > "$W/broken.sql.gz"
if bash "$HERE/pg-restore-test.sh" "$W/broken.sql.gz" >/dev/null 2>&1; then r=pass; else r=fail; fi
check "pg: a dump with an error fails" "$r" fail
echo "all ok"
