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

echo "== tests/58_resource_overlap_concurrency.sh" >>"$OUT"
ADMIN_PORT="$ADMIN_PORT" bash tests/58_resource_overlap_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in resource overlap concurrency test"; tail -25 "$OUT"; exit 1; }

echo "== tests/60_trainer_concurrency.sh" >>"$OUT"
ADMIN_PORT="$ADMIN_PORT" bash tests/60_trainer_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in trainer concurrency test"; tail -25 "$OUT"; exit 1; }

pass=$(grep -c 'PASS:' "$OUT" || true)
fail=$(grep -c 'TEST FAILED' "$OUT" || true)

# Per-file summary (one line per test file, from the "== tests/..." markers of the log), so a CI reader sees each file's count and not only the aggregate.
awk '/^== tests\// { f = $2; p[f] += 0; next } /PASS:/ { p[f]++ } /TEST FAILED/ { x[f]++ }
     END { for (k in p) printf "TEST-FILE %s pass=%d fail=%d\n", k, p[k], x[k] + 0 }' "$OUT" | sort

# The per-assertion lines of the two 1C-6 tests (57 single session, 58 real multi-session), so each required id can be read in the CI log.
grep -E 'PASS: (RC|RO|RS|RR|TS)-' "$OUT" | sed -E 's/^.*PASS: /ASSERT /' | sort -u

# Every id in db/ci/required-test-ids.expected must appear as a PASS line of THIS run; an id that is missing fails the run (a test file that
# silently stops running, or an id renamed, can no longer pass unnoticed behind an aggregate count).
missing=0
if [ -f ci/required-test-ids.expected ]; then
  while IFS= read -r id; do
    case "$id" in ''|'#'*) continue ;; esac
    if ! grep -qE "PASS: ${id}([ (]|$)" "$OUT"; then echo "REQUIRED TEST ID MISSING: $id"; missing=$((missing + 1)); fi
  done < ci/required-test-ids.expected
  echo "REQUIRED-IDS checked=$(grep -vcE '^(#|$)' ci/required-test-ids.expected) missing=$missing"
fi

echo "RESULT: $pass assertions passed, $fail failed  (full log: $OUT)"
[ "$fail" -eq 0 ] && [ "$missing" -eq 0 ]
