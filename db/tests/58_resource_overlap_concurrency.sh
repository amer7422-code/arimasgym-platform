#!/usr/bin/env bash
# 58: real multi-session tests for the Resource core (Phase 1C dose 1C-6, migration 0022).
#   RO-*  two or more sessions taking overlapping holds on one resource (and non-conflicting ones)
#   RS-*  a hold insert against a status change of the resource or of an ancestor, BOTH orderings; two simultaneous status changes
#   RR-*  two sessions releasing the same hold; a release against a status change; a reschedule that fails leaves the old hold ACTIVE
# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction, as a verified actor
# (the test key of 00_setup.sql: it proves the database path only, not the production issuer, which does not exist).
# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which session is blocked.
# All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler with a server pool of 1 queues the second client
# instead of letting it wait on a lock, and would hide exactly what is tested here. So these three runs (direct, pool-1, pool-2) add NO pooled evidence.
# Assumptions (stated): READ COMMITTED isolation (under REPEATABLE READ the same races appear as serialization failures); holds use fixed ranges in 2090
# (future) and 2020 (past), because now() is the transaction start and ranges near "now" would make the tests time-dependent.
# Ids RO-*, RS-* and RR-* are referenced by db/ci/unmodelled-coverage.map and db/ci/required-test-ids.expected.
# Scenario ids (the PG-05 coverage check looks for them as " ID:"; each assertion id such as RO-1f is in the messages below):
#   RO-1: an uncommitted hold makes an overlapping insert wait, then fail with 23P01
#   RO-2: the first insert is rolled back, so the waiting overlapping insert succeeds
#   RO-3: six sessions on one slot, exactly one commits
#   RO-4: adjacent holds and holds on other resources never wait
#   RS-1: a hold insert in flight makes a status change wait, then be refused (resource)
#   RS-2: a status change in flight makes a hold insert wait, then be refused (resource)
#   RS-3: the same through an ancestor (child hold against the parent's status change)
#   RS-4: the same through an ancestor (the parent's status change against a child hold)
#   RS-5: two simultaneous status changes serialise
#   RR-1: two sessions release the same hold, one wins, the other gets the already-released error
#   RR-2: a release against a status change of the resource, no deadlock
#   RR-3: a reschedule whose insert fails leaves the old hold ACTIVE
# Committed rows stay in the throwaway test database (the audit log is append-only and the runtime cannot delete); processes, advisory locks and temporary
# files are removed by the EXIT trap even when a step fails or times out.
set -euo pipefail
cd "$(dirname "$0")"
DP="${ADMIN_PORT:-${PGPORT:-5433}}"
T="/tmp/rc_conc.$$"; rm -rf "$T"; mkdir -p "$T"
A=00000000-0000-7000-8000-00000000000a
A1=00000000-0000-7000-8000-0000000000a1
OWN1=00000000-0000-7000-8000-0000000f0a01
RU=00000000-0000-7000-8000-0000000d8f01
ROLE58=00000000-0000-7000-8000-0000000d8f02
ASG58=00000000-0000-7000-8000-0000000d8f03
PIDS=()
SEQ=0

cleanup() {
  for p in ${PIDS[@]+"${PIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  PGPORT="$DP" psql -qtAX -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name LIKE 'c58\_%' AND pid <> pg_backend_pid()" >/dev/null 2>&1 || true
  rm -rf "$T"
}
trap cleanup EXIT

adm() { PGPORT="$DP" psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
Q="'"
esc() { printf '%s' "${1//$Q/$Q$Q}"; }
chk() { local m; m=$(esc "$2"); adm "SELECT core.set_tenant('$A'); SELECT tt.assert($1, '$m')" >/dev/null; }
ok() { local r=false m; if eval "$1"; then r=true; fi; m=$(esc "$2"); adm "SELECT tt.assert($r, '$m')" >/dev/null; }
nid() { SEQ=$((SEQ + 1)); NID=$(printf '00000000-0000-7000-8000-0000000d8%03x' "$SEQ"); }   # sets NID (never call in a subshell)

# one psql process = one real transaction as app_runtime in tenant A, as verified actor $3 (psql stops at the first error; the backend is named $1)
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
GATE() { printf "SELECT pg_advisory_xact_lock_shared(%s) \\\\g /dev/null\n" "$1"; }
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
  PGPORT="$DP" PGAPPNAME=c58_hold psql -qtAX -c "SELECT pg_advisory_lock($1); SELECT pg_sleep(600)" >/dev/null 2>&1 &
  PIDS+=("$!"); HOLD=$!
  wait_until "SELECT EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND objid = $1 AND granted)" 30
}
stop_hold() {
  adm "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'c58_hold'" >/dev/null
  wait "$HOLD" 2>/dev/null || true
}
parked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event = 'advisory')"; }
blocked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event <> 'advisory')"; }
kill_session() { adm "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = '$1'" >/dev/null; }

# ---------------------------------------------------------------- fixture (committed): a user that holds resource.hold.release in branch A1 only
adm "BEGIN; SET LOCAL session_replication_role = replica;
     INSERT INTO core.users (id, tenant_id, principal_type, email, status) VALUES ('$RU', '$A', 'STAFF', 'rc58-ru@a.test', 'ACTIVE');
     INSERT INTO core.roles (id, tenant_id, kind, name_en) VALUES ('$ROLE58', '$A', 'CUSTOM', 'RC58 hold releaser');
     INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES ('$A', '$ROLE58', 'resource.hold.release');
     INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES ('$ASG58', '$A', '$RU', '$ROLE58', 'BRANCHES', 'ACTIVE', '$OWN1', '$OWN1', now());
     INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES ('$A', '$ASG58', '$A1');
     COMMIT" >/dev/null

mkres() { # id code [parent]: a committed ACTIVE resource of A1 (nid supplies ids; the code is unique per run)
  if [ -n "${3:-}" ]; then
    asession c58_setup setup.out "$OWN1" "INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES ('$1', '$A', '$A1', '$3', 'ZONE', '$2', 'rc58 $2');"
  else
    asession c58_setup setup.out "$OWN1" "INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES ('$1', '$A', '$A1', 'COURT', '$2', 'rc58 $2');"
  fi
  grep -q DONE_COMMITTED "$T/setup.out"
}
mkhold() { # id resource start end [year-range text]: a committed ACTIVE hold
  asession c58_setup setup.out "$OWN1" "INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES ('$1', '$A', '$2', '$3', '$4');"
  grep -q DONE_COMMITTED "$T/setup.out"
}
hold_sql() { echo "INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES ('$A', '$1', '$2', '$3');"; }
status_of() { echo "(SELECT status FROM core.resources WHERE id = '$1')"; }
active_future() { echo "(SELECT count(*) FROM core.resource_holds WHERE resource_id = '$1' AND status = 'ACTIVE' AND ends_at > now())"; }

# ================================================================ RO: overlapping holds on one resource
# ---- RO-1: the first insert is in flight (uncommitted); the overlapping insert must WAIT for it, then fail with 23P01 once it commits
nid; R=$NID; mkres "$R" "RO1-$$"
start_hold 58001
bg asession c58_A a1.out "$OWN1" "$(hold_sql "$R" '2090-01-01 10:00+00' '2090-01-01 11:00+00')
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RO-1a session A inserted a hold and is parked uncommitted, holding the slot"
bg asession c58_B b1.out "$OWN1" "$(hold_sql "$R" '2090-01-01 10:30+00' '2090-01-01 11:30+00')"; PB=$LAST
ok "wait_until \"$(blocked c58_B)\" 30" "RO-1b session B (overlapping hold) is BLOCKED behind session A (pg_stat_activity: wait_event_type = Lock)"
sleep 1
ok "kill -0 $PB 2>/dev/null" "RO-1c one second later B is still waiting: it did not run past A's uncommitted hold"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "RO-1d both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a1.out" "RO-1e A's hold committed"
ok "grep -q resource_holds_no_overlap $T/b1.out && ! grep -q DONE_COMMITTED $T/b1.out" "RO-1f B was REFUSED by the exclusion constraint after waiting (23P01)"
chk "(SELECT count(*) FROM core.resource_holds WHERE resource_id = '$R' AND status = 'ACTIVE') = 1" "RO-1g final state: exactly one ACTIVE hold on the slot"

# ---- RO-2: the first insert is rolled back; the waiting overlapping insert must then SUCCEED
nid; R=$NID; mkres "$R" "RO2-$$"
start_hold 58001
bg asession c58_A a2.out "$OWN1" "$(hold_sql "$R" '2090-01-02 10:00+00' '2090-01-02 11:00+00')
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RO-2a session A holds the slot uncommitted"
bg asession c58_B b2.out "$OWN1" "$(hold_sql "$R" '2090-01-02 10:00+00' '2090-01-02 11:00+00')"; PB=$LAST
ok "wait_until \"$(blocked c58_B)\" 30" "RO-2b session B (same slot) is BLOCKED behind A"
kill_session c58_A; wait "$PA" 2>/dev/null || true
ok "wait_pid $PB 30" "RO-2c A's backend was terminated (its transaction rolled back); B proceeded"
stop_hold
ok "grep -q DONE_COMMITTED $T/b2.out" "RO-2d B committed its hold"
chk "(SELECT count(*) FROM core.resource_holds WHERE resource_id = '$R' AND status = 'ACTIVE') = 1" "RO-2e final state: exactly one ACTIVE hold (B's); the rolled-back one left nothing"

# ---- RO-3: six sessions take the same slot at once (a shared advisory gate releases them together): exactly one commits
nid; R=$NID; mkres "$R" "RO3-$$"
start_hold 58002
PIDS3=()
for i in 1 2 3 4 5 6; do
  bg asession "c58_N$i" "n$i.out" "$OWN1" "$(GATE 58002)
$(hold_sql "$R" '2090-01-03 10:00+00' '2090-01-03 11:00+00')"; PIDS3+=("$LAST")
done
ok "wait_until \"SELECT count(*) = 6 FROM pg_stat_activity WHERE application_name LIKE 'c58\\_N%' AND wait_event_type = 'Lock'\" 30" "RO-3a six sessions are queued at the gate"
stop_hold
all_done() { local p; for p in "$@"; do wait_pid "$p" 30 || return 1; done; }
ok 'all_done "${PIDS3[@]}"' "RO-3b all six finished (no deadlock, no hang)"
ok '[ "$(cat $T/n?.out | grep -c DONE_COMMITTED)" = 1 ]' "RO-3c exactly ONE of the six committed"
ok '[ "$(cat $T/n?.out | grep -c resource_holds_no_overlap)" = 5 ]' "RO-3d the other five were refused by the exclusion constraint"
chk "(SELECT count(*) FROM core.resource_holds WHERE resource_id = '$R' AND status = 'ACTIVE') = 1" "RO-3e final state: exactly one ACTIVE hold on the slot"

# ---- RO-4: adjacent holds and holds on different resources never block each other
nid; R=$NID; mkres "$R" "RO4A-$$"; nid; R2=$NID; mkres "$R2" "RO4B-$$"
start_hold 58001
bg asession c58_A a4.out "$OWN1" "$(hold_sql "$R" '2090-01-04 10:00+00' '2090-01-04 11:00+00')
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RO-4a session A holds 10:00-11:00 on resource 1 uncommitted"
asession c58_B b4.out "$OWN1" "$(hold_sql "$R" '2090-01-04 11:00+00' '2090-01-04 12:00+00')"
ok "grep -q DONE_COMMITTED $T/b4.out" "RO-4b an ADJACENT hold (11:00-12:00) committed while A was still in flight: [start, end) does not wait"
asession c58_C c4.out "$OWN1" "$(hold_sql "$R2" '2090-01-04 10:00+00' '2090-01-04 11:00+00')"
ok "grep -q DONE_COMMITTED $T/c4.out" "RO-4c the same slot on ANOTHER resource committed while A was still in flight"
stop_hold
ok "wait_pid $PA 30 && grep -q DONE_COMMITTED $T/a4.out" "RO-4d A committed once released"

# ================================================================ RS: hold insert against a status change (both orderings)
for target in INACTIVE ARCHIVED; do
  # ---- 1. the hold insert is in flight (resource share-locked, uncommitted); the status change must wait, then be refused (a future hold exists)
  nid; R=$NID; mkres "$R" "RS1${target:0:1}-$$"
  start_hold 58001
  bg asession c58_A a5.out "$OWN1" "$(hold_sql "$R" '2090-02-01 10:00+00' '2090-02-01 11:00+00')
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-1a($target) the hold insert is in flight and parked"
  bg asession c58_B b5.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$R';"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-1b($target) the status change is BLOCKED behind the hold insert (it holds FOR SHARE on the resource)"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30" "RS-1c($target) both finished (no deadlock)"
  ok "grep -q DONE_COMMITTED $T/a5.out && grep -q 'future ACTIVE hold' $T/b5.out && ! grep -q DONE_COMMITTED $T/b5.out" "RS-1d($target) the hold committed and the status change was REFUSED after re-reading the committed hold"
  chk "$(status_of "$R") = 'ACTIVE' AND $(active_future "$R") = 1" "RS-1e($target) final state: resource ACTIVE with its hold"

  # ---- 2. the status change is in flight (row locked, uncommitted); the hold insert must wait, then be refused (resource no longer ACTIVE)
  nid; R=$NID; mkres "$R" "RS2${target:0:1}-$$"
  start_hold 58001
  bg asession c58_A a6.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$R';
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-2a($target) the status change is in flight and parked"
  bg asession c58_B b6.out "$OWN1" "$(hold_sql "$R" '2090-02-02 10:00+00' '2090-02-02 11:00+00')"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-2b($target) the hold insert is BLOCKED behind the status change"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30" "RS-2c($target) both finished (no deadlock)"
  ok "grep -q DONE_COMMITTED $T/a6.out && grep -q 'every ancestor to be ACTIVE' $T/b6.out && ! grep -q DONE_COMMITTED $T/b6.out" "RS-2d($target) the status change committed and the hold was REFUSED after re-checking the status"
  chk "$(status_of "$R") = '$target' AND $(active_future "$R") = 0" "RS-2e($target) final state: resource $target and no ACTIVE future hold (INV-H holds)"

  # ---- 3. the same two orderings through an ANCESTOR: hold on the leaf against deactivation of the root
  nid; RP=$NID; mkres "$RP" "RS3P${target:0:1}-$$"; nid; RC=$NID; mkres "$RC" "RS3C${target:0:1}-$$" "$RP"
  start_hold 58001
  bg asession c58_A a7.out "$OWN1" "$(hold_sql "$RC" '2090-02-03 10:00+00' '2090-02-03 11:00+00')
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-3a($target) a hold on the CHILD is in flight (it share-locks the child and every ancestor)"
  bg asession c58_B b7.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$RP';"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-3b($target) the status change of the PARENT is BLOCKED behind the child's hold"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a7.out && grep -q 'future ACTIVE hold' $T/b7.out" "RS-3c($target) the child's hold committed and the parent's status change was REFUSED (descendant hold)"
  chk "$(status_of "$RP") = 'ACTIVE'" "RS-3d($target) final state: the parent stays ACTIVE"
  nid; RP=$NID; mkres "$RP" "RS4P${target:0:1}-$$"; nid; RC=$NID; mkres "$RC" "RS4C${target:0:1}-$$" "$RP"
  start_hold 58001
  bg asession c58_A a8.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$RP';
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-4a($target) the PARENT's status change is in flight"
  bg asession c58_B b8.out "$OWN1" "$(hold_sql "$RC" '2090-02-04 10:00+00' '2090-02-04 11:00+00')"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-4b($target) the hold on the CHILD is BLOCKED behind the parent's status change"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a8.out && grep -q 'every ancestor to be ACTIVE' $T/b8.out" "RS-4c($target) the parent's change committed and the child's hold was REFUSED (ancestor no longer ACTIVE)"
  chk "$(status_of "$RP") = '$target' AND $(active_future "$RC") = 0" "RS-4d($target) final state: parent $target, no ACTIVE future hold below it"

  # ---- 6. and 7. (closure patch) a THREE-level chain, grandparent -> parent -> grandchild: the lock covers every ancestor, not only the parent
  nid; RG=$NID; mkres "$RG" "RS6G${target:0:1}-$$"; nid; RM=$NID; mkres "$RM" "RS6M${target:0:1}-$$" "$RG"; nid; RL=$NID; mkres "$RL" "RS6L${target:0:1}-$$" "$RM"
  start_hold 58001
  bg asession c58_A a14.out "$OWN1" "$(hold_sql "$RL" '2090-02-05 10:00+00' '2090-02-05 11:00+00')
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-6a($target) a hold on the GRANDCHILD is in flight (it share-locks the grandchild, the parent and the grandparent)"
  bg asession c58_B b14.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$RG';"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-6b($target) the status change of the GRANDPARENT is BLOCKED behind the grandchild's hold"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a14.out && grep -q 'future ACTIVE hold' $T/b14.out && ! grep -q DONE_COMMITTED $T/b14.out" "RS-6c($target) the grandchild's hold committed and the grandparent's status change was REFUSED (descendant hold two levels down)"
  chk "$(status_of "$RG") = 'ACTIVE' AND $(active_future "$RL") = 1" "RS-6d($target) final state: the grandparent stays ACTIVE and the grandchild keeps its hold"
  nid; RG=$NID; mkres "$RG" "RS7G${target:0:1}-$$"; nid; RM=$NID; mkres "$RM" "RS7M${target:0:1}-$$" "$RG"; nid; RL=$NID; mkres "$RL" "RS7L${target:0:1}-$$" "$RM"
  start_hold 58001
  bg asession c58_A a15.out "$OWN1" "UPDATE core.resources SET status = '$target' WHERE id = '$RG';
$(PARK 58001)"; PA=$LAST
  ok "wait_until \"$(parked c58_A)\" 30" "RS-7a($target) the GRANDPARENT's status change is in flight"
  bg asession c58_B b15.out "$OWN1" "$(hold_sql "$RL" '2090-02-06 10:00+00' '2090-02-06 11:00+00')"; PB=$LAST
  ok "wait_until \"$(blocked c58_B)\" 30" "RS-7b($target) the hold on the GRANDCHILD is BLOCKED behind the grandparent's status change"
  stop_hold
  ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a15.out && grep -q 'every ancestor to be ACTIVE' $T/b15.out && ! grep -q DONE_COMMITTED $T/b15.out" "RS-7c($target) the grandparent's change committed and the grandchild's hold was REFUSED (an ancestor two levels up is no longer ACTIVE)"
  chk "$(status_of "$RG") = '$target' AND $(active_future "$RL") = 0" "RS-7d($target) final state: grandparent $target, no ACTIVE future hold below it"
done

# ---- RS-5: two simultaneous status changes of the same resource: they serialise; the second sees the first one's result
nid; R=$NID; mkres "$R" "RS5-$$"
start_hold 58001
bg asession c58_A a9.out "$OWN1" "UPDATE core.resources SET status = 'INACTIVE' WHERE id = '$R';
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RS-5a session A (ACTIVE -> INACTIVE) is in flight"
bg asession c58_B b9.out "$OWN1" "UPDATE core.resources SET status = 'ARCHIVED' WHERE id = '$R';"; PB=$LAST
ok "wait_until \"$(blocked c58_B)\" 30" "RS-5b session B (-> ARCHIVED) is BLOCKED behind A"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a9.out && grep -q DONE_COMMITTED $T/b9.out" "RS-5c both committed, one after the other (B re-evaluated the row A had changed)"
chk "$(status_of "$R") = 'ARCHIVED' AND (SELECT archived_at IS NOT NULL FROM core.resources WHERE id = '$R')" "RS-5d final state: ARCHIVED with archived_at set"

# ================================================================ RR: release
# ---- RR-1: two sessions release the same hold: one succeeds, the other gets the already-released error (never a silent second success)
nid; R=$NID; mkres "$R" "RR1-$$"; nid; H=$NID; mkhold "$H" "$R" '2090-03-01 10:00+00' '2090-03-01 11:00+00'
start_hold 58001
bg asession c58_A a10.out "$RU" "UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = '$H';
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RR-1a session A released the hold and is parked uncommitted"
bg asession c58_B b10.out "$RU" "UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'DUPLICATE' WHERE id = '$H';"; PB=$LAST
ok "wait_until \"$(blocked c58_B)\" 30" "RR-1b session B (second release of the same hold) is BLOCKED behind A"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "RR-1c both finished (no deadlock)"
ok "grep -q DONE_COMMITTED $T/a10.out && grep -q 'already released' $T/b10.out && ! grep -q DONE_COMMITTED $T/b10.out" "RR-1d one release succeeded and the other got the already-released error"
chk "(SELECT release_reason FROM core.resource_holds WHERE id = '$H') = 'CUSTOMER_CANCELLED' AND (SELECT count(*) FROM core.audit_log WHERE resource_id = '$H' AND action = 'security.resource_hold.released') = 1" "RR-1e final state: the first reason stands and exactly one security audit row exists"

# ---- RR-2: a release against a status change of the resource (lock order: the release locks the hold, then share-locks the resource; no cycle)
nid; R=$NID; mkres "$R" "RR2-$$"; nid; H=$NID; mkhold "$H" "$R" '2020-03-02 10:00+00' '2020-03-02 11:00+00'
start_hold 58001
bg asession c58_A a11.out "$OWN1" "UPDATE core.resources SET status = 'INACTIVE' WHERE id = '$R';
$(PARK 58001)"; PA=$LAST
ok "wait_until \"$(parked c58_A)\" 30" "RR-2a the resource's deactivation (a past hold does not stop it) is in flight"
bg asession c58_B b11.out "$RU" "UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'HOUSEKEEPING' WHERE id = '$H';"; PB=$LAST
ok "wait_until \"$(blocked c58_B)\" 30" "RR-2b the release is BLOCKED behind the deactivation (it needs the resource share lock)"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30 && grep -q DONE_COMMITTED $T/a11.out && grep -q DONE_COMMITTED $T/b11.out" "RR-2c both committed, one after the other, no deadlock"
chk "$(status_of "$R") = 'INACTIVE' AND (SELECT status FROM core.resource_holds WHERE id = '$H') = 'RELEASED'" "RR-2d final state: resource INACTIVE, hold RELEASED"

# ---- RR-3: a reschedule in ONE transaction (release the old slot, take the new one) whose insert fails with 23P01 leaves the old hold ACTIVE
nid; R=$NID; mkres "$R" "RR3-$$"; nid; H1=$NID; mkhold "$H1" "$R" '2090-04-01 10:00+00' '2090-04-01 11:00+00'; nid; H2=$NID; mkhold "$H2" "$R" '2090-04-01 14:00+00' '2090-04-01 15:00+00'
asession c58_A a12.out "$RU" "UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'RESCHEDULED' WHERE id = '$H1';
$(hold_sql "$R" '2090-04-01 14:30+00' '2090-04-01 15:30+00')"
ok "! grep -q DONE_COMMITTED $T/a12.out && grep -q resource_holds_no_overlap $T/a12.out" "RR-3a the reschedule's insert hit the exclusion constraint (23P01) and the transaction did not commit"
chk "(SELECT status FROM core.resource_holds WHERE id = '$H1') = 'ACTIVE' AND (SELECT release_reason FROM core.resource_holds WHERE id = '$H1') IS NULL" "RR-3b final state: the OLD hold is still ACTIVE (the release rolled back with the failed insert)"
asession c58_A a13.out "$RU" "UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'RESCHEDULED' WHERE id = '$H1';
$(hold_sql "$R" '2090-04-01 16:00+00' '2090-04-01 17:00+00')"
ok "grep -q DONE_COMMITTED $T/a13.out" "RR-3c the same reschedule to a free slot commits"
chk "(SELECT status FROM core.resource_holds WHERE id = '$H1') = 'RELEASED' AND (SELECT count(*) FROM core.resource_holds WHERE resource_id = '$R' AND status = 'ACTIVE') = 2" "RR-3d final state: old hold RELEASED, the other hold and the new one ACTIVE"
