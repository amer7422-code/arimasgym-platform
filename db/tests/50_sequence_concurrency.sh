#!/usr/bin/env bash
# 50: concurrent callers on ONE tenant series must get distinct, gap-free numbers.
set -euo pipefail
cd "$(dirname "$0")"
CLIENTS="${CLIENTS:-16}"; TXN="${TXN:-200}"
cat > /tmp/seq_bench.sql <<'EOF'
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('00000000-0000-7000-8000-00000000000a');
INSERT INTO tt.seq_log (v) SELECT core.next_sequence('invoice.concurrent');
COMMIT;
EOF
pgbench -n -c "$CLIENTS" -j 4 -t "$TXN" -f /tmp/seq_bench.sql >/tmp/seq_bench.out 2>&1 || { cat /tmp/seq_bench.out; exit 1; }
grep -E 'number of transactions actually processed|tps' /tmp/seq_bench.out
expected=$((CLIENTS * TXN))
psql -v ON_ERROR_STOP=1 -q -v exp="$expected" <<'EOF'
SELECT tt.assert((SELECT count(*) FROM tt.seq_log) = :exp, 'C01a all concurrent transactions committed');
SELECT tt.assert((SELECT count(DISTINCT v) FROM tt.seq_log) = :exp, 'C01b no duplicate numbers under concurrency');
SELECT tt.assert((SELECT min(v) = 1 AND max(v) = :exp FROM tt.seq_log), 'C01c numbers are exactly 1..N (gap-free)');
EOF
