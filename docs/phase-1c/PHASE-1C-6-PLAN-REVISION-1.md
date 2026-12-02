# Phase 1C-6 Plan, Revision 1 (owner review of 2026-12-02 19:46)

> **Status: DOCUMENTATION ONLY. NO IMPLEMENTATION AUTHORISED.** Supplements `PHASE-1C-6-PREEXECUTION-PLAN.md`; where the two differ, this revision governs. No migration, SQL, test, Prisma or application file is created or changed by it. Written by the agent that built 1C-5/1C-5b, so unreviewed by anyone independent.
> **Evidence classes:** (L) executed locally this session; (F) read from a repository file; (N) not verified.

## 0. Corrections to the first plan

| First plan | Correction |
|---|---|
| D-9: "maximum 24 h; reject a hold whose `ends_at` is in the past" | **Withdrawn.** No source supports a 24 h limit (see section 3), and a past-date rejection would block imports, restores and replays. |
| Section 3.2: "D13 will point to the hold" | Under-specified. The reference belongs to the scheduled occurrence, not to a member's Booking (section 1). |
| "Booking is owned by D13" taken to mean a booking needs a hold | A Booking is a member's reservation (glossary, F). Resource conflicts concern the **session** that uses a room (section 1). |
| Gate row recording the 19:35 sign-off | Qualified in section 8. |

## 1. D13 to D24 relationship (D-8, revised)

**Facts (F):** Resource is owned by D24; ClassDefinition, ClassSession, Booking, Waitlist and PtSession are owned by D13; D13 depends on D24, never the reverse (`B-domain-architecture.md`, `D-data-ownership-matrix.md`). CAP-D13-03 ("capacity and resource conflict checks (room, trainer)") is phase 1E. **(N)** The D13 tables do not exist; their columns, and whether a PT session occupies a resource, are not specified anywhere, so every D13 shape below is a design option, not a fact.

**Key observation:** a room is claimed by a *ClassSession* or *PtSession*; many member Bookings share one session. So the holder that points at a hold is the session (or a PT session), not each member Booking. The owner's question "how does a Booking find its hold" is answered through its session.

| | Option A: D13 keeps `resource_hold_id` | Option B: D13-owned association table | Option C: opaque owner on the hold |
|---|---|---|---|
| Shape | session row has composite FK `(tenant_id, resource_hold_id)` to `core.resource_holds`, `UNIQUE` | `d13.session_resource_holds(tenant_id, session_id, resource_hold_id UNIQUE, role)` with FKs to both | hold carries `owner_kind`, `owner_id` (no FK) |
| D24 depends on D13? | no | no | no, but a soft reference |
| Several resources per session (room + pool lane) | needs several columns | natural | natural |
| History of a replaced hold | lost unless the session keeps it | kept (rows are added, old stays RELEASED) | kept on the hold |
| Stops release of another session's hold | not in D24; in D13 | not in D24; in D13 | partly in D24 (release must name the owner) |
| Cost | simplest | one more table in 1E | PR-2 reviewed soft-reference line; the owner id cannot be checked by the database |

**Recommendation:** Option B for 1E, with D24 designed so that A and B both work: the hold has a stable id, no owner column, and is never deleted. Option C is not recommended (unverifiable reference, weakest integrity). The choice between A and B is **not final until the D13 model is written in 1E**; the owner already ruled that it must not be assumed.

**Residual risk, stated plainly:** with no owner column, D24 cannot itself stop one session's code from releasing another session's hold. Mitigations, none of which closes the gap in D24 alone: (1) D13's association row is the only legitimate path, and D13's database layer and application permission guard it in 1E; (2) D24 limits updates to the single transition below, so a wrong release cannot rewrite times; (3) every release is audited. This stays an **open item** for 1E, not a closed one.

## 2. Hold lifecycle (D-9 part 1)

- **States and transitions:** `ACTIVE` to `RELEASED` only. No reactivation (a trigger rejects any other status change). Rows are never deleted; times, resource and tenant are immutable after insert. `released_at` is set by the same update and is immutable once set.
- **Who:** the database cannot tell a D13 session from any other runtime caller (no owner column, section 1). Authority is by application permission, tracked for Phase 2 as `resource.hold.create` and `resource.hold.release` (names provisional, no codes added now). Platform administrators keep their existing role.
- **Reschedule, atomic:** one transaction. Order matters because the exclusion constraint is checked per statement: (1) lock the resource row `FOR SHARE`; (2) release the old hold; (3) insert the new hold; (4) update the D13 association in the same transaction. If step 3 fails with `23P01`, the transaction rolls back and the old hold is still ACTIVE. **(L)** to be repeated as a test; not yet run for this exact sequence.
- **Failed multi-step work:** all steps share one transaction, so there is no partial state. The one case the database cannot see is a hold created in a different transaction from its D13 association; the rule for D13 is "hold and association in the same transaction". An orphan hold would block its slot; a diagnostic query for holds with no association is a 1E item.
- **Optional supersession link:** `supersedes_hold_id` (nullable composite self-FK) to record "this hold replaced that one". Not required for correctness; **new decision D-11** (recommend no for 1C-6, add if D13 needs the chain).

## 3. Duration policy (D-9 part 2)

**Evidence searched (F):** `phase-1a/*.md` (capability matrix, data ownership, domain architecture, glossary, ADRs, risks), `phase-1c/PHASE-1C-REQUIREMENTS-PREP.md`, `H-phase-1b-1f-execution-plan.md`. Result: **no maximum duration, no minimum duration, no overnight or multi-day rule and no historical-booking or import requirement for D13/D24 is stated anywhere.** The only related text is "cancellation windows" in CAP-D13-02, which concerns cancellation, not length.

**Recommendation:** the database enforces only what is structural: `starts_at` and `ends_at` not null, `ends_at > starts_at`, UTC `timestamptz`. Any maximum length is **tenant policy owned by D13 in 1E** (a setting, not a constant in D24). One optional sanity bound, **decision D-9b:** reject ranges outside a wide window (for example 2000-01-01 to 2100-01-01) to stop typing errors from creating a range that blocks a resource for centuries; it encodes no business rule. **Past-dated and imported holds are allowed at the database level**; whether a tenant may create them is D13 policy. No imports are required by any document found.

## 4. Resource hierarchy (D-5, revised)

- **Rules:** `parent_id` is a composite FK to `core.resources(tenant_id, id)`; parent and child must share `branch_id`; a resource cannot be its own ancestor; depth capped (value to be ruled, **D-5b**, recommend 5).
- **Concurrent cycle prevention.** Two sessions (A under B, B under A) each see no cycle if they only read. Protocol: every `parent_id` change first takes a transaction-scoped advisory lock keyed on the branch (`pg_advisory_xact_lock` with a hash of `'core.resources.hierarchy:' || branch_id`), then walks the ancestors, then writes. Parent changes in one branch are serialised; other branches and hold traffic are unaffected. Alternative: row locks along the chain, which can deadlock on opposing updates and end with one session getting `40P01`; safe, but noisy. Recommend the advisory lock (no catalog object, no PG-05 impact).
- **Tests (real sessions, direct connection):** RH-1 opposing updates A to B and B to A: exactly one commits, the other fails with the cycle error, no cycle exists afterwards. RH-2 same with a three-resource ring. RH-3 reparent racing a `parent` insert. RH-4 depth cap under concurrent inserts. Same harness as test 55.
- **Holds on parent and child (new decision D-13):** recommend **independent**, because no document defines whether booking a zone occupies its courts, and an exclusion constraint cannot express containment. Consequence: the database will **not** stop a whole-pool hold overlapping a lane hold; D13's conflict check (CAP-D13-03) must walk the hierarchy in 1E. This is a stated limit, not a hidden one.

## 5. Resource status vs holds: exact locking protocol (D-6b)

1. **Hold insert** (BEFORE INSERT trigger): `SELECT status FROM core.resources WHERE tenant_id = NEW.tenant_id AND id = NEW.resource_id FOR SHARE`. Reject if absent or not `ACTIVE`. `FOR SHARE` is required: the foreign key alone takes only `FOR KEY SHARE`, which does not conflict with a status update.
2. **Status change to INACTIVE/ARCHIVED** (BEFORE UPDATE OF status): the row is already exclusively locked by the update; then `EXISTS (SELECT 1 FROM core.resource_holds WHERE tenant_id = OLD.tenant_id AND resource_id = OLD.id AND status = 'ACTIVE' AND ends_at > now())`; if true, raise a named error. Fixed order everywhere: resource row first, hold rows second.
3. **Orderings to test, two independent sessions, barrier-controlled:** (a) insert starts and holds the share lock, status change waits, then sees the committed hold and fails; (b) status change commits first, insert waits, re-reads the new status after the lock and fails. Plus: status change racing an insert whose range lies entirely in the past, and two status changes racing. Re-check after the lock is the point of the test, as in 1C-5b Finding 1.
4. **Future ACTIVE holds (recommended behaviour):** both INACTIVE and ARCHIVED are refused while any ACTIVE hold with `ends_at > now()` exists; the caller must release or move those holds first. ACTIVE holds already in the past do not block (they are history; D13 may never release completed sessions). Alternative for the owner: allow INACTIVE and refuse only ARCHIVED (**D-12**); temporary unavailability is properly a Closure (1E-11).
5. **Isolation assumption (N):** protocol assumes READ COMMITTED (the default). Under REPEATABLE READ the same races would surface as serialization failures instead; to be stated in the test header and checked in CI before any claim.
6. `now()` is the transaction start time, not wall-clock; stated so the test uses fixed future and past ranges rather than relative ones near "now".

## 6. PG-05 and Prisma (no compatibility claimed)

**Inventory (F, current):** `db/ci/unmodelled_inventory.sql` emits `check|...` only for `contype = 'c'`; an exclusion constraint appears only as a GiST line in the `sequence-or-index` kind (as the local probe showed, L).

**Planned change (decision D-10, approved by the owner in principle):** add a kind `exclusion|<schema>.<table>.<constraint>|<pg_get_constraintdef(oid)>` for `contype = 'x'`, so the constraint's name and exact definition (columns, operators, range expression, `WHERE` predicate) are pinned; the GiST index line stays as its own pinned entry. Any later change to the definition changes the pin and fails PG-05 until reviewed. Also an entry in `sql-authoritative-constraints.expected` stating the constraint is SQL-owned.

**Prisma (N):** Prisma has no schema construct for exclusion constraints (stated from general knowledge of Prisma, not verified here). Plan: mirror the two tables and columns only; the exclusion constraint and its GiST index are expected to be invisible to the schema; what `prisma migrate diff` prints is **unknown until CI runs**. Procedure: first CI run is allowed to show the diff, the exact lines are read from the log, and only then is `prisma-diff-allowed.expected` extended, with each line explained. Compatibility is not claimed before that run, and nothing is added to the pin speculatively.

## 7. CI evidence for tests 56 and 57

**Facts (F):** `db/run_tests.sh` writes shell-test output to a file and prints it only on failure; the final `RESULT:` line counts `PASS:` lines across everything. So the 1,307 figure cannot show that any single test ran, and 1C-5b's test 55 appears in CI only "by count" (already reported).

**Plan:**
1. Both new tests print one `PASS: <ID> ...` line per assertion with stable IDs (`RC-*` for test 56, `RO-*` for 57, `RH-*` hierarchy cases).
2. `run_tests.sh` prints, after each test file, a per-file summary to the console: `TEST-FILE <name> pass=<n> fail=<n>`. This is a change to an existing runner (not a migration), listed in the artefacts for authorisation.
3. A pinned file `db/ci/required-test-ids.expected` lists every required ID; a small check fails CI if any ID is missing from the log of any of the three runs.
4. **Direct, pool-1 and pool-2 reported separately**, as today, one `TEST-FILE` line per test per run. **Limit to state honestly:** test 57 must use the direct connection (like test 55, `ADMIN_PORT`) for barrier control, so its three runs exercise the same direct path and give **no PgBouncer evidence**; the pooled evidence for the new tables comes from the single-session test 56 under pool-1 and pool-2.
5. No claim of "CI passed" without the run id and these lines read from the log.

## 8. Acceptance-Gate accuracy (item 9)

- **What happened:** the owner's message of 2026-12-02 19:35 contains the words "I formally accept Phase 1C-5 together with Remediation Patch 1C-5b", and the owner's note in the same message says final acceptance is "subject to the independent review result". The gate row recorded the first and did not carry the second.
- **What exists (F):** `PROJECT-LOG.md` states "1C-5b is delivered for review, not accepted" (entry before the sign-off) and "no independent review exists". **No independent review report of 1C-5b is present in the repository or in anything the agent has seen.** The earlier independent review (six findings) concerned 1C-5, not the remediation.
- **Correction applied (docs only):** the 19:35 gate row now states that it records the owner's message, that the owner's own condition (acceptance subject to the independent review of 1C-5b) is **not yet evidenced**, and that the row must not be read as the outcome of that review. The agent records only what the owner said; the owner decides whether the acceptance stands as written or waits for the review. This revision does not change the owner's decision; it removes an over-statement.

## 9. Decisions, updated

| # | Item | Status / recommendation |
|---|---|---|
| D-1 | Overlap object = `resource_holds` | Direction approved by owner; relationship to D13 now in section 1 |
| D-2 | Types, no LOCKER | owner agrees |
| D-3 | Exclusive use; `capacity` descriptive only | owner agrees, with the explicit statement that capacity is information, not a guarantee; the column comment and `RESOURCE-CORE.md` say so |
| D-4 | Branch mandatory | owner agrees |
| D-5 | Hierarchy | advisory-lock protocol (section 4); **D-5b** depth cap (recommend 5) |
| D-6 | `btree_gist` | owner: conditional on proof that `app_migrator` can install it in the target CI. **Evidence now:** local only (L). The CI proof is the first CI run of the migration; if it fails, the work stops and is reported. Nothing is merged on the assumption it works. The production host remains **N** and must be confirmed by the owner |
| D-6b | Locking protocol | section 5 |
| D-7 | No replacement of `person_operation_audit()` without separate approval | owner agrees; holds and resources get status and release events through a separate small audit mechanism only if the owner approves, otherwise `audit_log` rows written by the application layer in Phase 2 (decision **D-7b**) |
| D-8 | D13 relationship | section 1; open until the D13 model exists; recommend B |
| D-9 | Lifecycle and duration | sections 2 and 3; 24 h withdrawn; **D-9b** sanity window optional |
| D-10 | Exclusion kind in PG-05 | owner agrees; section 6 |
| D-11 | `supersedes_hold_id` | recommend no for 1C-6 |
| D-12 | INACTIVE with future holds | recommend refuse both INACTIVE and ARCHIVED |
| D-13 | Parent and child hold independently | recommend independent, documented limit |

## 10. Unresolved questions for the owner

1. D13 shape (A or B), to be settled when D13 is designed; is it acceptable that 1C-6 leaves the cross-session release guard to D13?
2. D-7b: is a database-level audit trail for resource and hold changes required in 1C-6, or is application-level `audit_log` in Phase 2 acceptable?
3. D-6: which PostgreSQL host serves production, and may `btree_gist` be installed by the migration role there?
4. D-9b, D-5b, D-11, D-12, D-13 as listed above.

## 11. Unchanged

Migrations 0001 to 0020 byte-for-byte. Open items PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 (application half) remain OPEN. Person merge/unmerge NOT PRODUCTION-ENABLED; `core.employees` (any status) MERGE_BLOCKING. Status line "PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING". No 1C-6 implementation, no 1C-7.
