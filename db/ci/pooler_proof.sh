#!/usr/bin/env bash
# Proves that traffic really goes through PgBouncer (instead of assuming the port does).
#   pooler_proof.sh identity            print version and the settings that matter for transaction pooling
#   pooler_proof.sh traffic <database> <min_xacts>
#                                       fail unless PgBouncer counted at least <min_xacts> transactions for the database
# Statistics restart with each PgBouncer start, so the counter after a suite equals the suite's pooled traffic.
set -euo pipefail
export PGPASSWORD=postgres
adm() { psql -h 127.0.0.1 -p 6432 -U postgres -d pgbouncer "$@"; }

case "${1:-}" in
  identity)
    echo "--- PgBouncer identity (admin console on 6432) ---"
    adm -Atc "SHOW VERSION"
    adm -At -F ' = ' -c "SHOW CONFIG" | grep -E '^(pool_mode|default_pool_size|max_client_conn|auth_type|server_reset_query|server_reset_query_always|ignore_startup_parameters|listen_port) = '
    ;;
  traffic)
    DBN="${2:?database}"; MIN="${3:?min transactions}"
    echo "--- PgBouncer traffic for database $DBN ---"
    adm --csv -c "SHOW STATS" | awk -F, -v db="$DBN" -v min="$MIN" '
      NR==1 { for (i=1;i<=NF;i++) col[$i]=i; next }
      $1==db { x=$(col["total_xact_count"]); q=$(col["total_query_count"]);
               printf "database=%s total_xact_count=%s total_query_count=%s\n", db, x, q;
               found=1; if (x+0 < min+0) bad=1 }
      END { if (!found) { print "NO STATS ROW: traffic did not pass through the pooler"; exit 1 }
            if (bad) { print "FEWER TRANSACTIONS THAN EXPECTED (min " min ")"; exit 1 }
            print "ok: at least " min " transactions counted by the pooler" }'
    adm -c "SHOW POOLS" | head -8
    ;;
  *) echo "usage: pooler_proof.sh identity | traffic <db> <min>" >&2; exit 2 ;;
esac
