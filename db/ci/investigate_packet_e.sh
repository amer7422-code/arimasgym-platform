#!/usr/bin/env bash
# Investigates the PgBouncer warning seen in the first CI run:
#   WARNING ... got packet 'E' from server when not linked
# Hypothesis: it appears when the server side of an IDLE pooled connection is terminated (here: the database is dropped
# WITH (FORCE), which is what db/run_tests.sh does, or PostgreSQL shuts down at the end of the job). Not a client problem.
# This script reproduces exactly that and prints what PgBouncer logs and whether the pooler recovers.
set -euo pipefail
cd "$(dirname "$0")/.."
export PGPASSWORD=postgres
LOG=/tmp/pgb/pgbouncer-pool2.log
direct() { psql -h 127.0.0.1 -p 5432 -U postgres -qAt "$@"; }
pooled() { psql -h 127.0.0.1 -p 6432 -U postgres -qAt "$@"; }

bash ci/pgbouncer.sh start 2
direct -d postgres -c "DROP DATABASE IF EXISTS gym_probe WITH (FORCE)" -c "CREATE DATABASE gym_probe"
echo "pooled query before drop: $(pooled -d gym_probe -c 'SELECT 1')"
before=$(grep -c "got packet 'E' from server when not linked" "$LOG" || true)
echo "idle server connections for gym_probe held by the pooler:"
psql -h 127.0.0.1 -p 6432 -U postgres -d pgbouncer -c "SHOW SERVERS" | grep -E 'database|gym_probe' || true
direct -d postgres -c "DROP DATABASE gym_probe WITH (FORCE)"
sleep 2
after=$(grep -c "got packet 'E' from server when not linked" "$LOG" || true)
echo "'got packet E ... when not linked' occurrences: before drop=$before after drop=$after"
grep -E "got packet|WARNING" "$LOG" | tail -5 || true
direct -d postgres -c "CREATE DATABASE gym_probe"
echo "pooled query after recreate (must succeed): $(pooled -d gym_probe -c 'SELECT 2')"
direct -d postgres -c "DROP DATABASE gym_probe WITH (FORCE)"
bash ci/pgbouncer.sh stop
