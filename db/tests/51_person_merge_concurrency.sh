#!/usr/bin/env bash
# 51: person merge under concurrency (Phase 1C dose 1C-4). Real, committed transactions in separate sessions on the real roles.
# C-ids are referenced by db/ci/unmodelled-coverage.map. Fixture tables core.zz_* stand in for future domain tables (see 49_person_merge.sql);
# they stay in this throwaway database because the transfer ledger is append-only and keeps its registry rows.
set -euo pipefail
cd "$(dirname "$0")"
A=00000000-0000-7000-8000-00000000000a
M1=00000000-0000-7000-8000-0000000f0a21
M2=00000000-0000-7000-8000-0000000f0a22
M3=00000000-0000-7000-8000-0000000f0a23
M4=00000000-0000-7000-8000-0000000f0a24
P() { printf '00000000-0000-7000-8000-0000000c3%03x' "$1"; }
Z() { printf '00000000-0000-7000-8000-0000000c4%03x' "$1"; }
adm() { psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
chk() { adm "SELECT tt.assert($1, '$2')" >/dev/null; }
sess() { # actor, sql: one real transaction as app_runtime, tenant A, with the session actor set
  psql -v ON_ERROR_STOP=1 -qtAX 2>&1 <<EOF
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('$A') \g /dev/null
SELECT core.set_actor('$1') \g /dev/null
$2
COMMIT;
EOF
}
mkp() { adm "SELECT core.set_tenant('$A'); INSERT INTO core.persons (id, tenant_id, display_name) VALUES ('$(P "$1")', '$A', 'conc $1');" >/dev/null; }
mkrow() { adm "SELECT core.set_tenant('$A'); INSERT INTO core.$3 (id, tenant_id, person_id) VALUES ('$(Z "$1")', '$A', '$(P "$2")');" >/dev/null; }
propose() { sess "$1" "SELECT core.person_merge_propose('$(P "$2")', '$(P "$3")', 'concurrency $2 into $3', '$4');" | grep -E '^[0-9a-f-]{36}$' | tail -1; }
approve() { sess "$1" "SELECT core.person_merge_approve('$2');" >/dev/null; }
execop() { sess "$1" "SELECT core.person_merge_execute('$2');"; }

adm "SELECT tt.person_fixture_tables()" >/dev/null
for i in 1 2 11 12 13 21 22 23 24 31 32 41 42 51 52 53; do mkp "$i"; done
T=/tmp/pm_conc; rm -rf "$T"; mkdir -p "$T"

# ---- C02: the SAME approved operation executed by two executors at once: one executes, the other sees ALREADY_EXECUTED; everything moves once
mkrow 1 1 zz_activity; mkrow 2 1 zz_activity; mkrow 3 1 zz_activity
op=$(propose "$M1" 1 2 'key-c02-same-operation'); approve "$M2" "$op"
execop "$M3" "$op" >"$T/c02a" 2>&1 & execop "$M4" "$op" >"$T/c02b" 2>&1 & wait
r=$(cat "$T/c02a" "$T/c02b" | tr -d '\n')
chk "$(grep -l EXECUTED "$T/c02a" "$T/c02b" | wc -l) = 2" 'C02a both executors got an answer without an error'
chk "'$r' LIKE '%ALREADY_EXECUTED%' AND '$r' LIKE '%EXECUTED%' AND (SELECT count(*) FROM regexp_matches('$r', 'EXECUTED', 'g')) = 2" 'C02b exactly one execution and one ALREADY_EXECUTED'
chk "(SELECT count(*) FROM core.person_merges WHERE merged_id = '$(P 1)') = 1 AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = '$op') = 3 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = '$(P 2)') = 3 AND (SELECT count(*) FROM core.audit_log WHERE action = 'person.merged' AND details->>'operation_id' = '$op') = 1" 'C02c one merge record, three ledger rows, three rows moved, one audit row'

# ---- C03: overlapping chain 11->12 and 12->13 executed at once: exactly one wins, and no merged person ever has a person merged into it
mkrow 4 11 zz_activity
opx=$(propose "$M1" 11 12 'key-c03-chain-first'); approve "$M2" "$opx"
opy=$(propose "$M1" 12 13 'key-c03-chain-second'); approve "$M2" "$opy"
execop "$M3" "$opx" >"$T/c03a" 2>&1 & execop "$M4" "$opy" >"$T/c03b" 2>&1 & wait || true
n=$(cat "$T/c03a" "$T/c03b" | grep -c '^EXECUTED$' || true)
chk "$n = 1" 'C03a exactly one of the two overlapping chain operations executed'
chk "(SELECT count(*) FROM core.persons WHERE id IN ('$(P 11)', '$(P 12)', '$(P 13)') AND status = 'MERGED') = 1" 'C03b exactly one person of the three was merged away'
chk "NOT EXISTS (SELECT 1 FROM core.persons p WHERE p.status = 'MERGED' AND p.id IN ('$(P 11)', '$(P 12)', '$(P 13)') AND EXISTS (SELECT 1 FROM core.persons c WHERE c.merged_into = p.id))" 'C03c no merged person has another person merged into it (no chain)'
chk "(SELECT count(*) FROM core.person_merge_operations WHERE id IN ('$opx', '$opy') AND status = 'EXECUTED') = 1" 'C03d exactly one of the two operations is EXECUTED'

# ---- C04: the same proposal sent twice at once (same key, same request): one operation, both callers get its id
propose "$M1" 21 22 'key-c04-duplicate-proposal' >"$T/c04a" 2>&1 & propose "$M1" 21 22 'key-c04-duplicate-proposal' >"$T/c04b" 2>&1 & wait
chk "'$(cat "$T/c04a")' = '$(cat "$T/c04b")' AND (SELECT count(*) FROM core.person_merge_operations WHERE source_person_id = '$(P 21)') = 1" 'C04 concurrent duplicate proposals returned one operation and wrote one row'

# ---- C05: one source proposed into two different targets at once: exactly one proposal is accepted, the other is a unique violation
sess "$M1" "SELECT core.person_merge_propose('$(P 24)', '$(P 22)', 'concurrency 24 into 22', 'key-c05-source-to-b');" >"$T/c05a" 2>&1 &
sess "$M2" "SELECT core.person_merge_propose('$(P 24)', '$(P 23)', 'concurrency 24 into 23', 'key-c05-source-to-c');" >"$T/c05b" 2>&1 &
wait || true
msg=$(cat "$T/c05a" "$T/c05b" | tr -d "\n'")
chk "(SELECT count(*) FROM core.person_merge_operations WHERE source_person_id = '$(P 24)') = 1 AND '$msg' LIKE '%person_merge_ops_open_source_uq%'" 'C05 A into B and A into C proposed at once: one operation exists and the other proposal hit the open-source unique index'

# ---- C06: a concurrent change to a row that is being transferred: the merge waits for the row lock, then moves the committed row
mkrow 5 31 zz_activity; mkrow 6 31 zz_activity; mkrow 7 31 zz_activity
op6=$(propose "$M1" 31 32 'key-c06-concurrent-update'); approve "$M2" "$op6"
sess "$M4" "UPDATE core.zz_activity SET note = 'locked-then-committed' WHERE id = '$(Z 5)'; SELECT pg_sleep(3);" >"$T/c06a" 2>&1 &
sleep 1
execop "$M3" "$op6" >"$T/c06b" 2>&1 ; wait
chk "(SELECT count(*) FROM core.zz_activity WHERE person_id = '$(P 32)') = 3 AND (SELECT note FROM core.zz_activity WHERE id = '$(Z 5)') = 'locked-then-committed' AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = '$op6') = 3" 'C06 the merge waited for the concurrent writer, then moved all three rows including the one it changed'

# ---- C07: a failure in the middle of the transfer (second table poisoned) rolls everything back for real; the retry after the fix succeeds
mkrow 8 41 zz_activity; mkrow 9 41 zz_activity2
adm "UPDATE core.zz_activity2 SET note = 'poison' WHERE id = '$(Z 9)'" >/dev/null
op7=$(propose "$M1" 41 42 'key-c07-failure-retry'); approve "$M2" "$op7"
execop "$M3" "$op7" >"$T/c07a" 2>&1 || true
chk "'$(tr -d "\n'" <"$T/c07a")' LIKE '%poisoned row%'" 'C07a the execution failed on the poisoned second table'
chk "(SELECT status FROM core.persons WHERE id = '$(P 41)') = 'ACTIVE' AND (SELECT person_id FROM core.zz_activity WHERE id = '$(Z 8)') = '$(P 41)' AND (SELECT count(*) FROM core.person_merges WHERE merged_id = '$(P 41)') = 0 AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = '$op7') = 0 AND (SELECT status FROM core.person_merge_operations WHERE id = '$op7') = 'APPROVED'" 'C07b after the committed failure nothing moved, no ledger row, no merge record, operation still APPROVED'
adm "UPDATE core.zz_activity2 SET note = 'fixed' WHERE id = '$(Z 9)'" >/dev/null
execop "$M3" "$op7" >"$T/c07b" 2>&1
chk "'$(tr -d "\n" <"$T/c07b")' = 'EXECUTED' AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = '$op7') = 2 AND (SELECT status FROM core.persons WHERE id = '$(P 41)') = 'MERGED'" 'C07c the retry executed once and moved both rows'

# ---- C08: two different persons merged into the same survivor at once: both succeed, the survivor stays ACTIVE and untouched
mkrow 10 51 zz_activity; mkrow 11 52 zz_activity
o51=$(propose "$M1" 51 53 'key-c08-first-into-target'); approve "$M2" "$o51"
o52=$(propose "$M1" 52 53 'key-c08-second-into-target'); approve "$M2" "$o52"
execop "$M3" "$o51" >"$T/c08a" 2>&1 & execop "$M4" "$o52" >"$T/c08b" 2>&1 & wait || true
chk "'$(cat "$T/c08a" "$T/c08b" | tr -d "\n'")' LIKE '%EXECUTED%'" 'C08a at least one of the two merges into the same survivor executed'
chk "(SELECT status FROM core.persons WHERE id = '$(P 53)') = 'ACTIVE' AND (SELECT count(*) FROM core.persons WHERE merged_into = '$(P 53)') = (SELECT count(*) FROM core.person_merge_operations WHERE id IN ('$o51', '$o52') AND status = 'EXECUTED') AND (SELECT count(*) FROM core.zz_activity WHERE person_id = '$(P 53)') = (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id IN ('$o51', '$o52'))" 'C08b the survivor is ACTIVE; every executed merge moved exactly its rows into it'

# ---- C09: after all of this the schema guard is still clean (the fixture tables are classified) and every ledger row points at a classified REPOINTABLE relationship
chk "(SELECT count(*) FROM core.unregistered_person_references()) = 0 AND (SELECT count(*) FROM core.stale_person_registry_entries()) = 0" 'C09a the registry schema guard is clean after the concurrent runs'
chk "NOT EXISTS (SELECT 1 FROM core.person_merge_relationships l JOIN core.person_relationship_registry r ON r.id = l.registry_id WHERE r.classification <> 'REPOINTABLE')" 'C09b no ledger row names a relationship that is not REPOINTABLE'
