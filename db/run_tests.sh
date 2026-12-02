#!/usr/bin/env bash
# Rebuilds a throwaway database, applies migrations, runs every test, and fails on the first problem.
#   ADMIN_PORT  connection used to (re)create the DB and migrate (direct to PostgreSQL)
#   PGPORT      connection used by the tests (set to the PgBouncer port to test under pooling)
set -uo pipefail
cd "$(dirname "$0")"
export PGHOST="${PGHOST:-/tmp}" PGPORT="${PGPORT:-5433}" PGUSER="${PGUSER:-postgres}"
ADMIN_PORT="${ADMIN_PORT:-$PGPORT}"
DB="${TEST_DB:-gym_test}"
OUT="${OUT:-/tmp/db-test-output.txt}"
: > "$OUT"

PGPORT="$ADMIN_PORT" psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" >>"$OUT" 2>&1 || exit 1
PGPORT="$ADMIN_PORT" psql -v ON_ERROR_STOP=1 -qd postgres -c "CREATE DATABASE $DB" >>"$OUT" 2>&1 || exit 1
export PGDATABASE="$DB"
PGPORT="$ADMIN_PORT" ./migrate.sh >>"$OUT" 2>&1 || { echo "MIGRATION FAILED"; tail -20 "$OUT"; exit 1; }

for f in tests/*.sql; do
  echo "== $f" >>"$OUT"
  psql -v ON_ERROR_STOP=1 -q -f "$f" >>"$OUT" 2>&1 || { echo "FAILED in $f"; tail -15 "$OUT"; exit 1; }
done
echo "== tests/50_sequence_concurrency.sh" >>"$OUT"
bash tests/50_sequence_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in concurrency test"; tail -15 "$OUT"; exit 1; }

echo "== tests/51_person_merge_concurrency.sh" >>"$OUT"
bash tests/51_person_merge_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in person merge concurrency test"; tail -15 "$OUT"; exit 1; }

echo "== tests/52_registry_runtime_privileges.sh" >>"$OUT"
ADMIN_PORT="$ADMIN_PORT" bash tests/52_registry_runtime_privileges.sh >>"$OUT" 2>&1 || { echo "FAILED in registry runtime privilege test"; tail -15 "$OUT"; exit 1; }

echo "== tests/55_scope_lock_concurrency.sh" >>"$OUT"
ADMIN_PORT="$ADMIN_PORT" bash tests/55_scope_lock_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in scope-lock concurrency test"; tail -25 "$OUT"; exit 1; }

pass=$(grep -c 'PASS:' "$OUT" || true)
fail=$(grep -c 'TEST FAILED' "$OUT" || true)
echo "RESULT: $pass assertions passed, $fail failed  (full log: $OUT)"
[ "$fail" -eq 0 ]
