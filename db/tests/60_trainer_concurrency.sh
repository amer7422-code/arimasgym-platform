#!/usr/bin/env bash
# 60: real multi-session tests for the Trainer profile core (Phase 1C dose 1C-8, migration 0023).
#   TS-1  profile creation against the termination of its employee, BOTH orderings (C8-2)
#   TS-2  a specialty link against the archiving of the specialty, BOTH orderings
#   TS-3  a certification evidence link against the file turning DELETED, BOTH orderings
#   TS-4  two simultaneous verifications of one certification (two different verified actors)
#   TS-5  two simultaneous profiles for one employee
# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction, as a verified actor
# (the test key of 00_setup.sql: it proves the database path only, not the production issuer, which does not exist).
# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which session is blocked.
# All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler with a server pool of 1 queues the second client
# instead of letting it wait on a lock, and would hide exactly what is tested here. So these three runs (direct, pool-1, pool-2) add NO pooled evidence.
# Assumptions (stated): READ COMMITTED isolation. Where two sessions race and either may win (TS-4, TS-5), the assertions say "exactly one commits and the final
# state is consistent"; they never count one specific error text across sessions (the RO-3d lesson of 1C-6).
# Ids TS-* are referenced by db/ci/unmodelled-coverage.map and db/ci/required-test-ids.expected. Scenario ids (the PG-05 coverage check looks for " ID:"):
#   TS-1: the employee termination in flight makes a profile insert wait, then be refused; and the profile insert in flight makes the termination wait, then be refused
#   TS-2: the specialty archive in flight makes a link wait, then be refused; and the link in flight makes the archive wait, then succeed (the link predates it)
#   TS-3: the file DELETED in flight makes an evidence link wait, then be refused; and the link in flight makes the file update wait (STATED LIMIT: the link stays)
#   TS-4: two verifications of one certification: one verified event, one verifier, no deadlock
#   TS-5: two profiles for one employee: exactly one commits
# Committed rows stay in the throwaway test database (the audit log is append-only and the runtime cannot delete); processes, advisory locks and temporary
# files are removed by the EXIT trap even when a step fails or times out.
set -euo pipefail
cd "$(dirname "$0")"
DP="${ADMIN_PORT:-${PGPORT:-5433}}"
T="/tmp/tr_conc.$$"; rm -rf "$T"; mkdir -p "$T"
A=00000000-0000-7000-8000-00000000000a
A1=00000000-0000-7000-8000-0000000000a1
OWN1=00000000-0000-7000-8000-0000000f0a01
MGR=00000000-0000-7000-8000-0000000f0a03
PIDS=()
SEQ=0

cleanup() {
  for p in ${PIDS[@]+"${PIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  PGPORT="$DP" psql -qtAX -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name LIKE 'c60\_%' AND pid <> pg_backend_pid()" >/dev/null 2>&1 || true
  rm -rf "$T"
}
trap cleanup EXIT

adm() { PGPORT="$DP" psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
Q="'"
esc() { printf '%s' "${1//$Q/$Q$Q}"; }
chk() { local m; m=$(esc "$2"); adm "SELECT core.set_tenant('$A'); SELECT tt.assert($1, '$m')" >/dev/null; }
ok() { local r=false m; if eval "$1"; then r=true; fi; m=$(esc "$2"); adm "SELECT tt.assert($r, '$m')" >/dev/null; }
nid() { SEQ=$((SEQ + 1)); NID=$(printf '00000000-0000-7000-8000-0000000d9%03x' "$SEQ"); }   # sets NID (never call in a subshell)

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
  PGPORT="$DP" PGAPPNAME=c60_hold psql -qtAX -c "SELECT pg_advisory_lock($1); SELECT pg_sleep(600)" >/dev/null 2>&1 &
  PIDS+=("$!"); HOLD=$!
  wait_until "SELECT EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND objid = $1 AND granted)" 30
}
stop_hold() {
  adm "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'c60_hold'" >/dev/null
  wait "$HOLD" 2>/dev/null || true
}
parked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event = 'advisory')"; }
blocked() { echo "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$1' AND wait_event_type = 'Lock' AND wait_event <> 'advisory')"; }

# ---------------------------------------------------------------- committed fixtures (each scenario builds its own rows; ids come from nid, codes carry the process id)
mkemp() { # employee id; person id derived by the caller: an ACTIVE employee of branch A1
  nid; local p=$NID
  asession c60_setup setup.out "$OWN1" "INSERT INTO core.persons (id, tenant_id, display_name) VALUES ('$p', '$A', 'ts60 person');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES ('$1', '$A', '$p', DATE '2026-01-05', '$A1');"
  grep -q DONE_COMMITTED "$T/setup.out"
}
mkprofile() { # profile id, employee id
  asession c60_setup setup.out "$OWN1" "INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES ('$1', '$A', '$2', 'ts60 trainer');"
  grep -q DONE_COMMITTED "$T/setup.out"
}
mkspec() { # specialty id, code
  asession c60_setup setup.out "$OWN1" "INSERT INTO core.specialties (id, tenant_id, code, name_en) VALUES ('$1', '$A', '$2', 'ts60 specialty');"
  grep -q DONE_COMMITTED "$T/setup.out"
}
mkfile() { # a committed AVAILABLE DOCUMENT file (the triggers are off for the fixture row only)
  adm "BEGIN; SET LOCAL session_replication_role = replica;
       INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes, checksum_sha256, available_at)
       VALUES ('$1', '$A', 'DOCUMENT', 'AVAILABLE', '$A/$1', 'ts60.pdf', 'application/pdf', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now());
       COMMIT" >/dev/null
}
terminate_sql() { echo "UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = '$1';"; }
profile_sql() { echo "INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en) VALUES ('$A', '$1', 'ts60 racer');"; }
link_sql() { echo "INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES ('$A', '$1', '$2');"; }
cert_sql() { echo "INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, evidence_file_id) VALUES ('$A', '$1', 'ts60 cert', 'issuer', DATE '2025-01-10', '$2');"; }
all_done() { local p; for p in "$@"; do wait_pid "$p" 30 || return 1; done; }

# ================================================================ TS-1: profile creation against the termination of its employee
# ---- TS-1a: the termination is in flight (uncommitted); the profile insert must WAIT for it, then be refused (the employee is TERMINATED)
nid; E=$NID; mkemp "$E"
start_hold 60001
bg asession c60_A a1.out "$OWN1" "$(terminate_sql "$E")
$(PARK 60001)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-1a session A terminated the employee and is parked uncommitted"
bg asession c60_B b1.out "$OWN1" "$(profile_sql "$E")"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-1b session B (profile for that employee) is BLOCKED behind the termination (pg_stat_activity: wait_event_type = Lock)"
sleep 1
ok "kill -0 $PB 2>/dev/null" "TS-1c one second later B is still waiting: it did not run past the uncommitted termination"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-1d both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a1.out && ! grep -q DONE_COMMITTED $T/b1.out" "TS-1e the termination committed and the profile insert was REFUSED after waiting"
chk "(SELECT status FROM core.employees WHERE id = '$E') = 'TERMINATED' AND (SELECT count(*) FROM core.trainer_profiles WHERE employee_id = '$E') = 0" "TS-1f final state: employee TERMINATED and no profile for it"

# ---- TS-1g: the profile insert is in flight (uncommitted); the termination must WAIT for it, then be refused (a live profile exists)
nid; E=$NID; mkemp "$E"
start_hold 60001
bg asession c60_A a1g.out "$OWN1" "$(profile_sql "$E")
$(PARK 60001)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-1g session A inserted a profile and is parked uncommitted"
bg asession c60_B b1g.out "$OWN1" "$(terminate_sql "$E")"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-1h session B (termination of that employee) is BLOCKED behind the profile insert"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-1i both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a1g.out && ! grep -q DONE_COMMITTED $T/b1g.out" "TS-1j the profile committed and the termination was REFUSED after waiting"
chk "(SELECT status FROM core.employees WHERE id = '$E') = 'ACTIVE' AND (SELECT count(*) FROM core.trainer_profiles WHERE employee_id = '$E' AND status = 'ACTIVE') = 1" "TS-1k final state: employee ACTIVE with exactly one ACTIVE profile"

# ================================================================ TS-2: a specialty link against the archiving of the specialty
nid; E=$NID; mkemp "$E"; nid; P=$NID; mkprofile "$P" "$E"
nid; S=$NID; mkspec "$S" "TS2A-$$"
start_hold 60002
bg asession c60_A a2.out "$OWN1" "UPDATE core.specialties SET status = 'ARCHIVED' WHERE id = '$S';
$(PARK 60002)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-2a session A archived the specialty and is parked uncommitted"
bg asession c60_B b2.out "$OWN1" "$(link_sql "$P" "$S")"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-2b session B (a link to that specialty) is BLOCKED behind the archive"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-2c both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a2.out && ! grep -q DONE_COMMITTED $T/b2.out" "TS-2d the archive committed and the link was REFUSED after waiting"
chk "(SELECT status FROM core.specialties WHERE id = '$S') = 'ARCHIVED' AND (SELECT count(*) FROM core.trainer_specialties WHERE specialty_id = '$S') = 0" "TS-2e final state: specialty ARCHIVED and no link to it"

nid; S=$NID; mkspec "$S" "TS2B-$$"
start_hold 60002
bg asession c60_A a2g.out "$OWN1" "$(link_sql "$P" "$S")
$(PARK 60002)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-2f session A inserted a link and is parked uncommitted"
bg asession c60_B b2g.out "$OWN1" "UPDATE core.specialties SET status = 'ARCHIVED' WHERE id = '$S';"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-2g session B (archive of that specialty) is BLOCKED behind the link insert"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-2h both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a2g.out && grep -q DONE_COMMITTED $T/b2g.out" "TS-2i both committed: the link first, then the archive (an archived specialty keeps the links made before it)"
chk "(SELECT status FROM core.specialties WHERE id = '$S') = 'ARCHIVED' AND (SELECT count(*) FROM core.trainer_specialties WHERE specialty_id = '$S' AND status = 'ACTIVE') = 1
     AND (SELECT l.created_at <= s.archived_at FROM core.trainer_specialties l JOIN core.specialties s ON s.id = l.specialty_id WHERE l.specialty_id = '$S')" "TS-2j final state: specialty ARCHIVED, one ACTIVE link that was created before the archive"

# ================================================================ TS-3: a certification evidence link against the file turning DELETED
nid; E=$NID; mkemp "$E"; nid; P=$NID; mkprofile "$P" "$E"
nid; F=$NID; mkfile "$F"
start_hold 60003
bg asession c60_A a3.out "$OWN1" "UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'ts60 deleted' WHERE id = '$F';
$(PARK 60003)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-3a session A turned the file DELETED and is parked uncommitted"
bg asession c60_B b3.out "$OWN1" "$(cert_sql "$P" "$F")"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-3b session B (a certification with that file as evidence) is BLOCKED behind the file update"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-3c both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a3.out && ! grep -q DONE_COMMITTED $T/b3.out" "TS-3d the file update committed and the evidence link was REFUSED after waiting"
chk "(SELECT status FROM core.file_objects WHERE id = '$F') = 'DELETED' AND (SELECT count(*) FROM core.trainer_certifications WHERE evidence_file_id = '$F') = 0" "TS-3e final state: file DELETED and no certification points at it"

nid; F=$NID; mkfile "$F"
start_hold 60003
bg asession c60_A a3g.out "$OWN1" "$(cert_sql "$P" "$F")
$(PARK 60003)"; PA=$LAST
ok "wait_until \"$(parked c60_A)\" 30" "TS-3f session A linked the evidence and is parked uncommitted"
bg asession c60_B b3g.out "$OWN1" "UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'ts60 deleted' WHERE id = '$F';"; PB=$LAST
ok "wait_until \"$(blocked c60_B)\" 30" "TS-3g session B (the file turning DELETED) is BLOCKED behind the evidence link"
stop_hold
ok "wait_pid $PA 30 && wait_pid $PB 30" "TS-3h both sessions finished once A was released (no deadlock, no hang)"
ok "grep -q DONE_COMMITTED $T/a3g.out && grep -q DONE_COMMITTED $T/b3g.out" "TS-3i both committed: the link first (the file was AVAILABLE at link time), then the file update"
chk "(SELECT status FROM core.file_objects WHERE id = '$F') = 'DELETED' AND (SELECT count(*) FROM core.trainer_certifications WHERE evidence_file_id = '$F') = 1" "TS-3j STATED LIMIT: the file is DELETED and the link stays (the database sees metadata only; the rule is AVAILABLE at link time)"

# ================================================================ TS-4: two simultaneous verifications of one certification (two verified actors)
nid; C=$NID
asession c60_setup setup.out "$OWN1" "INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, issued_on) VALUES ('$C', '$A', '$P', 'ts60 verify', 'issuer', DATE '2025-01-10');"
grep -q DONE_COMMITTED "$T/setup.out"
start_hold 60004
bg asession c60_N1 n41.out "$OWN1" "$(GATE 60004)
UPDATE core.trainer_certifications SET status = 'VERIFIED' WHERE id = '$C';"; P41=$LAST
bg asession c60_N2 n42.out "$MGR" "$(GATE 60004)
UPDATE core.trainer_certifications SET status = 'VERIFIED' WHERE id = '$C';"; P42=$LAST
ok "wait_until \"SELECT count(*) = 2 FROM pg_stat_activity WHERE application_name LIKE 'c60\\_N%' AND wait_event_type = 'Lock'\" 30" "TS-4a two sessions (two different verified actors) are queued at the gate"
stop_hold
ok "all_done $P41 $P42" "TS-4b both finished (no deadlock, no hang)"
chk "(SELECT status FROM core.trainer_certifications WHERE id = '$C') = 'VERIFIED' AND (SELECT verified_by_actor FROM core.trainer_certifications WHERE id = '$C') IN ('$OWN1', '$MGR')" "TS-4c final state: VERIFIED by exactly one of the two actors"
chk "(SELECT count(*) FROM core.audit_log WHERE resource_id = '$C' AND action = 'security.trainer_certification.verified') = 1
     AND (SELECT actor_id FROM core.audit_log WHERE resource_id = '$C' AND action = 'security.trainer_certification.verified') = (SELECT verified_by_actor FROM core.trainer_certifications WHERE id = '$C')" "TS-4d exactly one verification event is audited, and its actor is the recorded verifier"

# ================================================================ TS-5: two simultaneous profiles for one employee
nid; E=$NID; mkemp "$E"
start_hold 60005
PIDS5=()
for i in 1 2; do
  bg asession "c60_M$i" "m$i.out" "$OWN1" "$(GATE 60005)
$(profile_sql "$E")"; PIDS5+=("$LAST")
done
ok "wait_until \"SELECT count(*) = 2 FROM pg_stat_activity WHERE application_name LIKE 'c60\\_M%' AND wait_event_type = 'Lock'\" 30" "TS-5a two sessions are queued at the gate"
stop_hold
ok 'all_done "${PIDS5[@]}"' "TS-5b both finished (no deadlock, no hang)"
ok '[ "$(cat $T/m?.out | grep -c DONE_COMMITTED)" = 1 ]' "TS-5c exactly ONE of the two committed"
chk "(SELECT count(*) FROM core.trainer_profiles WHERE employee_id = '$E' AND status <> 'ARCHIVED') = 1" "TS-5d final state: exactly one live profile for the employee"
echo "60_trainer_concurrency: done"
