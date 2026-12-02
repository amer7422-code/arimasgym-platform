#!/usr/bin/env bash
# 55: real two-session concurrency tests (Phase 1C dose 1C-5b, remediation of the independent acceptance review of 1C-5).
#   LK-*  a department (0019) or a branch (0007) is added to a PENDING role assignment while that assignment is being activated
#   EK-*  employee numbers, the one-live-employee-per-person rule, and a Person merge proposal against a new employee record
# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction.
# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which
# session is blocked behind which. All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler
# with a server pool of 1 queues the second client instead of letting it wait on a lock, and would hide exactly what is tested here.
# Ids LK-* and EK-* are referenced by db/ci/unmodelled-coverage.map. The LK ids are built from the scope kind (P=LK-D departments, P=LK-C branches);
# index of the ones the map names, as they appear in the output: LK-D1b LK-D1f LK-D1h LK-D2b LK-D3b LK-D3e LK-C1b LK-C1f LK-C2b LK-C3b LK-C3e LK-Z.
# Committed rows stay in the throwaway test database (the audit log is append-only and the runtime cannot delete); processes, advisory
# locks and temporary files are removed by the EXIT trap even when a step fails or times out.
set -euo pipefail
cd "$(dirname "$0")"
DP="${ADMIN_PORT:-${PGPORT:-5433}}"
T="/tmp/lk_conc.$$"; rm -rf "$T"; mkdir -p "$T"
A=00000000-0000-7000-8000-00000000000a
B=00000000-0000-7000-8000-00000000000b
A1=00000000-0000-7000-8000-0000000000a1
A2=00000000-0000-7000-8000-0000000000a2
B1=00000000-0000-7000-8000-0000000000b1
OWN1=00000000-0000-7000-8000-0000000f0a01
MGR=00000000-0000-7000-8000-0000000f0a03
TRN=00000000-0000-7000-8000-0000000f0a06
M1=00000000-0000-7000-8000-0000000f0a21
M2=00000000-0000-7000-8000-0000000f0a22
DEPA=00000000-0000-7000-8000-0000000e8a01
DEPB=00000000-0000-7000-8000-0000000e8a02
PIDS=()
SEQ=0

cleanup() {
  for p in ${PIDS[@]+"${PIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  PGPORT="$DP" psql -qtAX -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name LIKE 'c55\_%' AND pid <> pg_backend_pid()" >/dev/null 2>&1 || true
  if [ -n "${LK_KEEP:-}" ]; then cp -r "$T" "${LK_KEEP}" 2>/dev/null || true; fi
  rm -rf "$T"
}
trap cleanup EXIT

adm() { PGPORT="$DP" psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
Q="'"
esc() { printf '%s' "${1//$Q/$Q$Q}"; }   # a message may contain an apostrophe
chk() { local m; m=$(esc "$2"); adm "SELECT tt.assert($1, '$m')" >/dev/null; }
chkt() { local m; m=$(esc "$2"); adm "SELECT core.set_tenant('$A'); SELECT tt.assert($1, '$m')" >/dev/null; }   # needs the tenant context (permission functions)
ok() { local r=false m; if eval "$1"; then r=true; fi; m=$(esc "$2"); adm "SELECT tt.assert($r, '$m')" >/dev/null; }   # a shell condition as an assertion
nid() { SEQ=$((SEQ + 1)); NID=$(printf '00000000-0000-7000-8000-0000000e8%03x' "$SEQ"); }   # sets NID (never call in a subshell)

# one psql process = one real transaction as app_runtime in tenant $3 (psql stops at the first error; the backend is named $1)
session() { # name outfile tenant sql-body
  PGPORT="$DP" PGAPPNAME="$1" psql -v ON_ERROR_STOP=1 -qtAX >"$T/$2" 2>&1 <<EOF || true
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('$3') \g /dev/null
$4
COMMIT;
SELECT 'DONE_COMMITTED';
EOF
}
# the same, as a verified actor (person merge functions need one)
asession() { # name outfile actor sql-body
  PGPORT="$DP" PGAPPNAME="$1" psql -v ON_ERROR_STOP=1 -qtAX >"$T/$2" 2>&1 <<EOF || true
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('$A') \g /dev/null
SELECT tt.as_actor('$3') \g /dev/null
$4
COMMIT;
SELECT 'DONE_COMMITTED';
EOF
}
bg() { "$@" & PIDS+=("$!"); LAST=$!; }
PARK() { printf "SELECT 'PARKED';\nSELECT pg_advisory_xact_lock(%s) \\\\g /dev/null\n" "$1"; }
wait_until() { # sql returning t, seconds
  local i=0 n=$(($2 * 5)) r
  while [ "$i" -lt "$n" ]; do
    r=$(adm "$1" 2>/dev/null || true)
    [ "$r" = t ] && return 0
    sleep 0.2; i=$((i + 1))
  done
  return 1
}
wait_pid() { # pid, seconds
  local i=0 n=$(($2 * 5))
  while kill -0 "$1" 2>/dev/null && [ "$i" -lt "$n" ]; do sleep 0.2; i=$((i + 1)); done
  if kill -0 "$1" 2>/dev/null; then return 1; fi
  wait "$1" 2>/dev/null || true
  return 0
}
start_hold() { # session-level advisory lock $1, held by its own backend until stop_hold
  PGPORT="$DP" PGAPPNAME=c55_hold psql -qtAX -c "SELECT pg_advisory_lock($1); SELECT pg_sleep(600)" >/dev/null 2>&1 &
  PIDS+=("$!"); HOLD=$!
  wait_until "SELECT EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND objid = $1 AND granted)" 30
}
stop_hold() {
  adm "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'c55_hold'" >/dev/null
  wait "$HOLD" 2>/dev/null || true
}
parked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event = 'advisory')"; }
blocked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event <> 'advisory')"; }

# ---------------------------------------------------------------- fixture (committed): two departments, the trainer role and one of its permissions
adm "BEGIN; SELECT core.set_tenant('$A');
     INSERT INTO core.departments (id, tenant_id, branch_id, code, name_en) VALUES ('$DEPA', '$A', '$A1', 'LK-A$$', 'lock test dept of A1'), ('$DEPB', '$A', '$A2', 'LK-B$$', 'lock test dept of A2');
     COMMIT" >/dev/null
RTRN=$(adm "SELECT id FROM core.roles WHERE tenant_id = '$A' AND system_key = 'trainer'")
PERM=$(adm "SELECT min(permission_code) FROM core.role_permissions WHERE tenant_id = '$A' AND role_id = '$RTRN'")
pending_asg() { # id kind: a committed PENDING assignment of the trainer role to TRN, proposed by the manager of branch A1, with its first scope row
  local id=$1 kind=$2
  if [ "$kind" = DEPARTMENT ]; then
    session c55_setup setup.out "$A" "INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('$id', '$A', '$TRN', '$RTRN', 'DEPARTMENT', '$MGR');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES ('$A', '$id', '$DEPA');"
  else
    session c55_setup setup.out "$A" "INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('$id', '$A', '$TRN', '$RTRN', 'BRANCHES', '$MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES ('$A', '$id', '$A1');"
  fi
}
activate() { echo "UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = '$MGR', decided_at = now() WHERE id = '$1';"; }
add_scope() { # asg kind(DEPARTMENT|BRANCHES) the-extra-scope-row (outside the authority of the manager of A1)
  if [ "$2" = DEPARTMENT ]; then
    echo "INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES ('$A', '$1', '$3');"
  else
    echo "INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES ('$A', '$1', '$3');"
  fi
}
scope_count() { # asg kind
  if [ "$2" = DEPARTMENT ]; then echo "(SELECT count(*) FROM core.role_assignment_departments WHERE assignment_id = '$1')"; else echo "(SELECT count(*) FROM core.role_assignment_branches WHERE assignment_id = '$1')"; fi
}
holds() { # kind user target(out of scope row id)
  if [ "$1" = DEPARTMENT ]; then echo "core.has_permission_in_department('$2', '$PERM', '$3')"; else echo "core.has_permission('$2', '$PERM', '$3')"; fi
}

snap() { # what the assignee holds now, in the approved scope and in the out-of-authority one (uses the loop variables kind, IN, OUT)
  adm "SELECT core.set_tenant('$A'); SELECT ($(holds "$kind" "$TRN" "$IN"))::text || ',' || ($(holds "$kind" "$TRN" "$OUT"))::text" | tail -1
}
# ================================================================ LK-D*: DEPARTMENT scope.   LK-C*: BRANCHES scope.  Same three scenarios each.
for kind in DEPARTMENT BRANCHES; do
  if [ "$kind" = DEPARTMENT ]; then P=LK-D; IN=$DEPA; OUT=$DEPB; else P=LK-C; IN=$A1; OUT=$A2; fi

  # ---- 1. the activation holds the parent lock first; the late insert (outside the manager's authority) must wait, then be refused
  nid; asg=$NID; pending_asg "$asg" "$kind"
  start_hold 55001
  bg session c55_A a1.out "$A" "$(activate "$asg")
$(PARK 55001)"; PA=$LAST
  ok "wait_until \"$(parked c55_A)\" 30" "${P}1a session A updated the assignment (activation) and is parked inside its transaction, holding its locks"
  bg session c55_B b1.out "$A" "$(add_scope "$asg" "$kind" "$OUT")"; PB=$LAST
  ok "wait_until \"$(blocked c55_B)\" 30" "${P}1b session B (insert of a scope row outside the approver's authority) is BLOCKED behind session A (pg_stat_activity: wait_event_type = Lock)"
  sleep 1
  ok "kill -0 $PB 2>/dev/null" "${P}1c one second later B is still waiting: the insert did not run past the activation"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30" "${P}1d both sessions finished once A was released (no deadlock, no hang)"
  ok "grep -q DONE_COMMITTED $T/a1.out" "${P}1e the activation committed"
  ok "grep -q 'only to a PENDING assignment' $T/b1.out && ! grep -q DONE_COMMITTED $T/b1.out" "${P}1f the late insert was REFUSED after waiting (the assignment is no longer PENDING)"
  chk "(SELECT status FROM core.role_assignments WHERE id = '$asg') = 'ACTIVE' AND $(scope_count "$asg" "$kind") = 1" "${P}1g final state: ACTIVE with exactly the one scope row the approver's authority covered"
  chkt "$(holds "$kind" "$TRN" "$IN") IS TRUE AND $(holds "$kind" "$TRN" "$OUT") IS FALSE" "${P}1h effective permission: the assignee holds the permission inside the approved scope and NOT in the one that was refused"

  # ---- 2. the insert commits first; the activation must see it and refuse (the approver and proposer lack authority over it)
  nid; asg=$NID; pending_asg "$asg" "$kind"; S0=$(snap)
  session c55_B b2.out "$A" "$(add_scope "$asg" "$kind" "$OUT")"
  ok "grep -q DONE_COMMITTED $T/b2.out" "${P}2a the extra scope row (outside the manager's authority) committed first, while the assignment was still PENDING"
  session c55_A a2.out "$A" "$(activate "$asg")" || true
  ok "grep -q 'does not hold' $T/a2.out && ! grep -q DONE_COMMITTED $T/a2.out" "${P}2b the activation re-read the COMPLETE committed scope and was REFUSED: the proposer lacks authority over the late row"
  chk "(SELECT status FROM core.role_assignments WHERE id = '$asg') = 'PENDING' AND $(scope_count "$asg" "$kind") = 2" "${P}2c final state: still PENDING, both scope rows stored, nothing was activated"
  ok '[ "$(snap)" = "$S0" ]' "${P}2d effective permission: the assignee holds exactly what it held before (the refused activation granted nothing)"

  # ---- 3. the insert is IN FLIGHT (parent lock held, not committed) when the activation starts: the activation must wait, then see the row
  nid; asg=$NID; pending_asg "$asg" "$kind"; S0=$(snap)
  start_hold 55001
  bg session c55_B b3.out "$A" "$(add_scope "$asg" "$kind" "$OUT")
$(PARK 55001)"; PB=$LAST
  ok "wait_until \"$(parked c55_B)\" 30" "${P}3a session B inserted the extra scope row and is parked uncommitted, holding the parent lock"
  bg session c55_A a3.out "$A" "$(activate "$asg")"; PA=$LAST
  ok "wait_until \"$(blocked c55_A)\" 30" "${P}3b session A (activation) is BLOCKED behind B's uncommitted insert (pg_stat_activity: wait_event_type = Lock)"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30" "${P}3c both sessions finished once B was released"
  ok "grep -q DONE_COMMITTED $T/b3.out" "${P}3d the insert committed"
  ok "grep -q 'does not hold' $T/a3.out && ! grep -q DONE_COMMITTED $T/a3.out" "${P}3e the waiting activation then judged the committed set and was REFUSED"
  chk "(SELECT status FROM core.role_assignments WHERE id = '$asg') = 'PENDING' AND $(scope_count "$asg" "$kind") = 2" "${P}3f final state: still PENDING with both scope rows"
  ok '[ "$(snap)" = "$S0" ]' "${P}3g effective permission: the assignee holds exactly what it held before (the refused activation granted nothing)"
done
chk "(SELECT count(*) FROM pg_stat_activity WHERE application_name LIKE 'c55\_%' AND application_name <> 'c55_hold') = 0" 'LK-Z no test session is left connected after the scope-lock cases'

# ================================================================ EK-1: concurrent hires, employee numbers
person() { printf '00000000-0000-7000-8000-0000000e9%d%02x' "$1" "$2"; }   # kind (1 tenant A, 2 tenant B, 3 same-person rounds, 4 merge races), index
adm "BEGIN; SELECT core.set_tenant('$A');
     INSERT INTO core.persons (id, tenant_id, display_name) SELECT ('00000000-0000-7000-8000-0000000e91' || lpad(to_hex(g), 2, '0'))::uuid, '$A', 'lock hire A ' || g FROM generate_series(1, 12) g;
     INSERT INTO core.persons (id, tenant_id, display_name) SELECT ('00000000-0000-7000-8000-0000000e93' || lpad(to_hex(g), 2, '0'))::uuid, '$A', 'same person ' || g FROM generate_series(1, 4) g;
     INSERT INTO core.persons (id, tenant_id, display_name) SELECT ('00000000-0000-7000-8000-0000000e94' || lpad(to_hex(g), 2, '0'))::uuid, '$A', 'merge race ' || g FROM generate_series(1, 24) g;
     SELECT core.set_tenant('$B');
     INSERT INTO core.persons (id, tenant_id, display_name) SELECT ('00000000-0000-7000-8000-0000000e92' || lpad(to_hex(g), 2, '0'))::uuid, '$B', 'lock hire B ' || g FROM generate_series(1, 6) g;
     COMMIT" >/dev/null
hire() { echo "SELECT pg_advisory_xact_lock_shared($1) \\g /dev/null
INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES ('$2', '$3', DATE '2026-03-01', '$4');"; }
base_a=$(adm "SELECT count(*) FROM core.employees WHERE tenant_id = '$A'")
base_b=$(adm "SELECT count(*) FROM core.employees WHERE tenant_id = '$B'")
start_hold 55002
for i in $(seq 1 12); do bg session "c55_h$i" "h$i.out" "$A" "$(hire 55002 "$A" "$(person 1 "$i")" "$A1")"; done
for i in $(seq 1 6); do bg session "c55_hb$i" "hb$i.out" "$B" "$(hire 55002 "$B" "$(person 2 "$i")" "$B1")"; done
ok "wait_until \"SELECT count(*) = 18 FROM pg_stat_activity WHERE application_name LIKE 'c55\\_h%' AND application_name <> 'c55_hold' AND wait_event = 'advisory'\" 60" 'EK-1a eighteen hiring sessions (12 in tenant A, 6 in tenant B) are all waiting at the barrier'
stop_hold
ok "wait_until \"SELECT count(*) = 0 FROM pg_stat_activity WHERE application_name LIKE 'c55\\_h%' AND application_name <> 'c55_hold'\" 60" 'EK-1b all eighteen sessions finished once the barrier opened'
ok "[ \"\$(grep -l DONE_COMMITTED $T/h*.out | wc -l)\" -eq 18 ]" 'EK-1c all eighteen hires committed (no error, no deadlock)'
chk "(SELECT count(*) FROM core.employees WHERE tenant_id = '$A') - $base_a = 12 AND (SELECT count(DISTINCT employee_no) FROM core.employees WHERE tenant_id = '$A') = (SELECT count(*) FROM core.employees WHERE tenant_id = '$A')" 'EK-1d tenant A: twelve new employees, every employee number of the tenant is distinct (committed data)'
chk "(SELECT max(employee_no) - min(employee_no) + 1 FROM core.employees WHERE tenant_id = '$A') = (SELECT count(*) FROM core.employees WHERE tenant_id = '$A')" 'EK-1e tenant A numbers are gap-free (min..max has no hole)'
chk "(SELECT count(*) FROM core.employees WHERE tenant_id = '$B') - $base_b = 6 AND (SELECT count(DISTINCT employee_no) FROM core.employees WHERE tenant_id = '$B') = (SELECT count(*) FROM core.employees WHERE tenant_id = '$B') AND (SELECT max(employee_no) - min(employee_no) + 1 FROM core.employees WHERE tenant_id = '$B') = (SELECT count(*) FROM core.employees WHERE tenant_id = '$B')" 'EK-1f tenant B: six new employees with their own distinct, gap-free series'
chk "(SELECT min(employee_no) FROM core.employees WHERE tenant_id = '$B') = $base_b + 1 AND (SELECT min(employee_no) FROM core.employees WHERE tenant_id = '$A') = $base_a + 1" 'EK-1g the two tenants number independently: each series starts right after its own earlier employees, whatever the other tenant did at the same moment'
chk "(SELECT count(*) FROM core.employees e WHERE e.person_id::text LIKE '00000000-0000-7000-8000-0000000e91%' OR e.person_id::text LIKE '00000000-0000-7000-8000-0000000e92%') = 18 AND (SELECT count(*) FROM core.employee_branch_assignments a JOIN core.employees e ON e.tenant_id = a.tenant_id AND e.id = a.employee_id WHERE (e.person_id::text LIKE '00000000-0000-7000-8000-0000000e91%' OR e.person_id::text LIKE '00000000-0000-7000-8000-0000000e92%') AND a.status = 'ACTIVE') = 18" 'EK-1h every new employee has exactly one ACTIVE primary branch assignment'
chk "NOT EXISTS (SELECT 1 FROM core.employees e JOIN core.persons p ON p.tenant_id = e.tenant_id AND p.id = e.person_id WHERE e.tenant_id <> p.tenant_id)" 'EK-1i no employee names a person of another tenant'

# ================================================================ EK-2: the same Person hired twice at the same instant (four rounds)
for r in 1 2 3 4; do
  per=$(person 3 "$r")
  start_hold 55003
  bg session "c55_s${r}a" "s${r}a.out" "$A" "$(hire 55003 "$A" "$per" "$A1")"; PA=$LAST
  bg session "c55_s${r}b" "s${r}b.out" "$A" "$(hire 55003 "$A" "$per" "$A1")"; PB=$LAST
  ok "wait_until \"SELECT count(*) = 2 FROM pg_stat_activity WHERE application_name LIKE 'c55\\_s${r}%' AND wait_event = 'advisory'\" 30" "EK-2a$r round $r: both hiring sessions wait at the barrier"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30" "EK-2b$r round $r: both sessions finished (the loser waited for the winner's commit, no deadlock)"
  ok "[ \"\$(grep -l DONE_COMMITTED $T/s${r}a.out $T/s${r}b.out | wc -l)\" -eq 1 ] && [ \"\$(cat $T/s${r}a.out $T/s${r}b.out | grep -c employees_one_live_per_person_uq)\" -eq 1 ]" "EK-2c$r round $r: exactly ONE hire committed and the other got the unique violation employees_one_live_per_person_uq"
  chk "(SELECT count(*) FROM core.employees WHERE person_id = '$per') = 1 AND (SELECT count(*) FROM core.employee_branch_assignments a JOIN core.employees e ON e.tenant_id = a.tenant_id AND e.id = a.employee_id WHERE e.person_id = '$per') = 1 AND (SELECT count(*) FROM core.audit_log WHERE action = 'security.employee.created' AND resource_id IN (SELECT id FROM core.employees WHERE person_id = '$per')) = 1" "EK-2d$r round $r: one employee, one branch assignment and one audit row remain: no partial duplicate state"
done
chk "(SELECT max(employee_no) - min(employee_no) + 1 FROM core.employees WHERE tenant_id = '$A') = (SELECT count(*) FROM core.employees WHERE tenant_id = '$A')" 'EK-2e after four losing hires rolled back, the numbers of tenant A are still gap-free (a rolled-back number is not consumed)'

# ================================================================ EK-3: a merge PROPOSAL against a new employee record (D-4: the block must not depend on timing)
inv() { # person: the invariant, per person: never an employee record AND an open or executed merge operation for it
  echo "NOT (EXISTS (SELECT 1 FROM core.employees WHERE person_id = '$1') AND EXISTS (SELECT 1 FROM core.person_merge_operations WHERE status IN ('PROPOSED','APPROVED','EXECUTED') AND '$1' IN (source_person_id, target_person_id)))"
}
propose() { echo "SELECT core.person_merge_propose('$1', '$2', 'timing test $3', 'key-ek3-$3');"; }
hire_one() { echo "INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES ('$A', '$1', DATE '2026-03-01', '$A1');"; }
# 3a: the proposal is in flight (uncommitted) when the hire starts
S=$(person 4 1); D=$(person 4 2)
start_hold 55004
bg asession c55_M m3a.out "$M1" "$(propose "$S" "$D" 3a)
$(PARK 55004)"; PM=$LAST
ok "wait_until \"$(parked c55_M)\" 30" 'EK-3a1 the merge proposal is written and parked uncommitted'
bg session c55_H h3a.out "$A" "$(hire_one "$S")"; PH=$LAST
sleep 2
stop_hold
ok "wait_pid $PM 30 && wait_pid $PH 30" 'EK-3a2 both sessions finished'
ok "[ \"\$(grep -l DONE_COMMITTED $T/m3a.out $T/h3a.out | wc -l)\" -eq 1 ]" 'EK-3a3 exactly ONE of the proposal and the hire committed: they cannot both succeed'
chk "$(inv "$S")" 'EK-3a4 final state: the source person has NOT both an employee record and an open merge operation'
# 3b: the hire is in flight (uncommitted) when the proposal starts
S=$(person 4 3); D=$(person 4 4)
start_hold 55004
bg session c55_H h3b.out "$A" "$(hire_one "$S")
$(PARK 55004)"; PH=$LAST
ok "wait_until \"$(parked c55_H)\" 30" 'EK-3b1 the hire is written and parked uncommitted'
bg asession c55_M m3b.out "$M1" "$(propose "$S" "$D" 3b)"; PM=$LAST
sleep 2
stop_hold
ok "wait_pid $PM 30 && wait_pid $PH 30" 'EK-3b2 both sessions finished'
ok "[ \"\$(grep -l DONE_COMMITTED $T/m3b.out $T/h3b.out | wc -l)\" -eq 1 ]" 'EK-3b3 exactly ONE of the hire and the proposal committed: they cannot both succeed'
chk "$(inv "$S")" 'EK-3b4 final state: the source person has NOT both an employee record and an open merge operation'
# 3c: the same race for the TARGET person, and eight rounds started at the same instant (a pure timing test)
for r in 1 2 3 4 5 6 7 8; do
  S=$(person 4 $((4 + r))); D=$(person 4 $((12 + r)))
  start_hold 55005
  if [ $((r % 2)) -eq 0 ]; then X=$S; else X=$D; fi
  bg asession "c55_m$r" "m3c$r.out" "$M1" "SELECT pg_advisory_xact_lock_shared(55005) \\g /dev/null
$(propose "$S" "$D" "3c$r")"; PM=$LAST
  bg session "c55_hh$r" "h3c$r.out" "$A" "SELECT pg_advisory_xact_lock_shared(55005) \\g /dev/null
$(hire_one "$X")"; PH=$LAST
  ok "wait_until \"SELECT count(*) = 2 FROM pg_stat_activity WHERE application_name IN ('c55_m$r', 'c55_hh$r') AND wait_event = 'advisory'\" 30" "EK-3c1.$r round $r: proposal and hire (of the $([ "$X" = "$S" ] && echo source || echo target)) wait at the barrier"
  stop_hold
  ok "wait_pid $PM 30 && wait_pid $PH 30" "EK-3c2.$r round $r: both finished"
  ok "[ \"\$(grep -l DONE_COMMITTED $T/m3c$r.out $T/h3c$r.out | wc -l)\" -eq 1 ]" "EK-3c3.$r round $r: exactly one of the two committed"
  chk "$(inv "$S") AND $(inv "$D")" "EK-3c4.$r round $r: final state is consistent for both persons"
done
# 3d: an APPROVAL in flight does not let a hire through (the operation is already PROPOSED and committed, so the hire sees it)
S=$(person 4 21); D=$(person 4 22)
OP=$(PGPORT="$DP" psql -v ON_ERROR_STOP=1 -qtAX 2>&1 <<EOF | grep -E '^[0-9a-f-]{36}$' | tail -1 || true
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('$A') \g /dev/null
SELECT tt.as_actor('$M1') \g /dev/null
SELECT core.person_merge_propose('$S', '$D', 'timing test 3d', 'key-ek3-3d');
COMMIT;
EOF
)
start_hold 55004
bg asession c55_M m3d.out "$M2" "SELECT core.person_merge_approve('$OP');
$(PARK 55004)"; PM=$LAST
ok "wait_until \"$(parked c55_M)\" 30" 'EK-3d1 the approval is written and parked uncommitted'
bg session c55_H h3d.out "$A" "$(hire_one "$S")"; PH=$LAST
ok "wait_until \"$(blocked c55_H)\" 30" 'EK-3d2 the hire is BLOCKED behind the in-flight approval (it waits on the Person row lock the approval holds)'
stop_hold
ok "wait_pid $PM 30 && wait_pid $PH 30" 'EK-3d3 both sessions finished once the approval was released'
ok "grep -q 'open merge operation' $T/h3d.out && ! grep -q DONE_COMMITTED $T/h3d.out" 'EK-3d5 the waiting hire then saw the open operation and was REFUSED'
chk "NOT EXISTS (SELECT 1 FROM core.employees WHERE person_id = '$S') AND (SELECT status FROM core.person_merge_operations WHERE id = '$OP') = 'APPROVED'" 'EK-3d4 final state: no employee record, the operation is APPROVED'
chk "(SELECT count(*) FROM pg_stat_activity WHERE application_name LIKE 'c55\_%' AND application_name <> 'c55_hold') = 0" 'EK-Z no test session is left connected at the end'
