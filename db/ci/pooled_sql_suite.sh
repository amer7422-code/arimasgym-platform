#!/usr/bin/env bash
# The SQL suite with every test statement sent through PgBouncer at a given server pool size.
#   pooled_sql_suite.sh <pool_size>
# Database creation and migrations go direct (ADMIN_PORT=5432); tests, including the 16-client concurrency run,
# go through the pooler. At least 3,200 pooled transactions are expected from the concurrency run alone.
set -euo pipefail
cd "$(dirname "$0")/.."
POOL="${1:?pool size}"
export PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres

bash ci/pgbouncer.sh start "$POOL"
bash ci/pooler_proof.sh identity
ADMIN_PORT=5432 PGPORT=6432 ./run_tests.sh
echo "--- concurrency evidence (pool_size=$POOL, through PgBouncer) ---"
grep -E 'C01|number of transactions actually processed|tps' /tmp/db-test-output.txt
bash ci/pooler_proof.sh traffic gym_test 3200
bash ci/pgbouncer.sh stop
