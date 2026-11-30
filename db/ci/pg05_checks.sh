#!/usr/bin/env bash
# Gate item PG-05 (ADR-29), criteria 1-5. Run from anywhere; needs psql, pg_dump, PgBouncer and the Prisma CLI (npx).
#   1. migrate.sh applies every migration to an empty database over the DIRECT connection and is idempotent on re-run.
#   2. The same run through the pooled endpoint: the outcome is recorded as it happened (accepted or refused).
#   3. `prisma migrate diff` between the migrated database and prisma/schema.prisma; any difference fails.
#   4. Inventory of objects Prisma cannot model, compared with a pinned list; any unlisted difference fails.
#   5. Shadow database: stated in the output (this diff form needs none).
# CI-only credentials.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGPASSWORD=postgres
OUT=/tmp/pg05
rm -rf "$OUT"; mkdir -p "$OUT"
fail=0
bad() { echo "PG05 FAIL: $*"; fail=1; }
trap 'db/ci/pgbouncer.sh stop >/dev/null 2>&1 || true' EXIT

N_FILES=$(ls db/migrations/*.sql | wc -l)
echo "== PG05 environment =="
psql -qAt -d postgres -c "SELECT version()"
npx prisma --version | head -8

echo "== PG05-1 migrate.sh on an empty database, DIRECT (port 5432) =="
psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS gym_pg05 WITH (FORCE)" -c "CREATE DATABASE gym_pg05"
PGDATABASE=gym_pg05 db/migrate.sh > "$OUT/run1.txt" 2>&1; rc1=$?
cat "$OUT/run1.txt"
applied=$(grep -c '^apply ' "$OUT/run1.txt")
[ "$rc1" -eq 0 ] || bad "first run exit code $rc1"
[ "$applied" -eq "$N_FILES" ] || bad "first run applied $applied of $N_FILES files"
dump() { pg_dump -s -d "$1" | grep -vE '^\\(un)?restrict '; }
dump gym_pg05 > "$OUT/dump1.sql"
PGDATABASE=gym_pg05 db/migrate.sh > "$OUT/run2.txt" 2>&1; rc2=$?
cat "$OUT/run2.txt"
[ "$rc2" -eq 0 ] || bad "re-run exit code $rc2"
[ "$(grep -c '^skip ' "$OUT/run2.txt")" -eq "$N_FILES" ] || bad "re-run did not skip all $N_FILES files"
[ "$(grep -c '^apply ' "$OUT/run2.txt")" -eq 0 ] || bad "re-run applied something"
dump gym_pg05 > "$OUT/dump2.sql"
if diff -q "$OUT/dump1.sql" "$OUT/dump2.sql" >/dev/null; then echo "schema dump identical after re-run"; else bad "schema changed on re-run"; diff "$OUT/dump1.sql" "$OUT/dump2.sql" | head -40; fi
echo "RESULT PG05-1: files=$N_FILES applied=$applied rerun_skipped=$(grep -c '^skip ' "$OUT/run2.txt") rc=$rc1/$rc2"

echo "== PG05-2 the same migrations THROUGH PgBouncer (port 6432, transaction mode, pool 1) =="
db/ci/pgbouncer.sh start 1
psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS gym_pg05_pooled WITH (FORCE)" -c "CREATE DATABASE gym_pg05_pooled"
PGHOST=127.0.0.1 PGPORT=6432 PGDATABASE=gym_pg05_pooled db/migrate.sh > "$OUT/pooled.txt" 2>&1; rcp=$?
cat "$OUT/pooled.txt"
echo "pooled migrate exit code: $rcp"
if [ "$rcp" -eq 0 ]; then
  dump gym_pg05_pooled > "$OUT/dump_pooled.sql"
  if diff -q "$OUT/dump1.sql" "$OUT/dump_pooled.sql" >/dev/null; then pooled_schema=identical-to-direct; else pooled_schema=DIFFERENT-from-direct; fi
  echo "RESULT PG05-2: pooled run ACCEPTED, resulting schema $pooled_schema (not refused; policy is to run migrations over DIRECT_URL only)"
else
  echo "RESULT PG05-2: pooled run REFUSED or failed (exit $rcp)"
fi
db/ci/pgbouncer.sh stop

echo "== PG05-3 prisma migrate diff (database gym_pg05 -> prisma/schema.prisma) =="
echo "Shadow database: none is needed for this form (--from-url / --to-schema-datamodel); no CREATE DATABASE right is required of the role."
export DATABASE_URL="postgresql://postgres:postgres@localhost:5432/gym_pg05?schema=core"
export DIRECT_URL="$DATABASE_URL"
npx prisma migrate diff --from-url "$DATABASE_URL" --to-schema-datamodel prisma/schema.prisma --script --exit-code > "$OUT/diff.sql" 2> "$OUT/diff.err"; rcd=$?
cat "$OUT/diff.sql"; cat "$OUT/diff.err"
ALLOWED=db/ci/prisma-diff-allowed.expected
case "$rcd" in
  0) if [ -f "$ALLOWED" ]; then bad "no drift reported but $ALLOWED still lists allowed differences (stale)"; else echo "RESULT PG05-3: no drift (exit 0)"; fi ;;
  2) if [ -f "$ALLOWED" ] && diff -B "$OUT/diff.sql" "$ALLOWED" > "$OUT/diff.cmp"; then
       echo "RESULT PG05-3: the only differences are the pinned, deliberately unmodelled ones in $ALLOWED"
     else
       bad "prisma migrate diff reports differences that are not in $ALLOWED"; [ -f "$ALLOWED" ] && cat "$OUT/diff.cmp"
     fi ;;
  *) bad "prisma migrate diff failed to run (exit $rcd)" ;;
esac

echo "== PG05-4 inventory of objects Prisma does not model =="
psql -v ON_ERROR_STOP=1 -qAt -d gym_pg05 -f db/ci/unmodelled_inventory.sql | LC_ALL=C sort > "$OUT/inventory.txt"
cat "$OUT/inventory.txt"
echo "inventory lines: $(wc -l < "$OUT/inventory.txt")"
if [ -f db/ci/unmodelled-objects.expected ]; then
  if diff "$OUT/inventory.txt" db/ci/unmodelled-objects.expected > "$OUT/inventory.diff"; then echo "RESULT PG05-4: inventory equals the pinned list"; else bad "inventory differs from db/ci/unmodelled-objects.expected"; cat "$OUT/inventory.diff"; fi
else
  bad "db/ci/unmodelled-objects.expected does not exist yet (pin the list after reviewing the output above)"
fi

echo "== PG05-4b coverage of the inventory by named SQL tests (db/ci/unmodelled-coverage.map) =="
awk -F'|' '{k=$1"|"$2; if ($1=="grant") {split($3,a,":"); k=k"|"a[1]} print k}' "$OUT/inventory.txt" | LC_ALL=C sort -u > "$OUT/keys.txt"
covered=0; uncovered=0
while IFS= read -r key; do
  line=$(grep -F -- "$key=" db/ci/unmodelled-coverage.map | head -1)
  if [ -z "$line" ]; then bad "inventory object has no entry in the coverage map: $key"; continue; fi
  ids=${line#*=}
  if [ "$ids" = "UNCOVERED" ]; then uncovered=$((uncovered+1)); echo "UNCOVERED: $key"; continue; fi
  ok=1
  for id in ${ids//,/ }; do
    grep -rqE "[' ]$id[ :]" db/tests || { bad "coverage map names test $id for $key but no such test exists in db/tests"; ok=0; }
  done
  [ "$ok" -eq 1 ] && covered=$((covered+1))
done < "$OUT/keys.txt"
echo "RESULT PG05-4b: objects=$(wc -l < "$OUT/keys.txt") covered_by_named_test=$covered uncovered=$uncovered"

echo "== PG05 summary: $([ "$fail" -eq 0 ] && echo PASS || echo FAIL) =="
exit "$fail"
