# Phase 1C-6 Final Pre-Execution Plan: D24 Resource core (CC-02 / CC-03)

> **Status update 2026-12-03 01:42: 1C-6 HAS BEEN BUILT as migration 0022, authorised by the owner ("ابدا في 1c-6", then confirmed by question), and is NOT ACCEPTED.** See `docs/phase-1c/RESOURCE-CORE.md` for what was built and the deviations from this plan, and `docs/PROJECT-LOG.md` (2026-12-03 01:42) for the local and CI evidence. D-6 stays OPEN. The text below is the plan as it stood before the build; it is kept as written, and where the build differs, RESOURCE-CORE.md governs.
>
> **D-14 alignment 2026-12-03 (closure patch, documentation only): sections 4, 5.2, 9 and 11 below describe a release path through a SECURITY DEFINER function `core.release_resource_hold`. That function was NOT built and is no longer the design.** The owner ruled on 2026-12-03 02:17 that the mechanism as built in migration 0022 is accepted: a guarded `UPDATE` on `core.resource_holds` (column privilege on `status`, `released_at`, `release_reason` only; BEFORE UPDATE guard `core.resource_holds_guard()`; verified trusted actor; `core.has_permission(actor, 'resource.hold.release', branch)` check in the resource's branch), with **no additional SECURITY DEFINER function** (the S05 pin stays at six). Wherever the text below says "seventh function", "release only through the function", or `security.resource_hold.release` written by a definer function, read the guarded-UPDATE mechanism and `docs/phase-1c/RESOURCE-CORE.md` instead (the audit event is `security.resource_hold.released`, written by the audit trigger). The conditions of that ruling (documents aligned; wrong-tenant and post-status-change release rejections verified) are met by the closure patch tests RC-09a to RC-09g in `db/tests/57_resource_core.sql`; D-6 stays OPEN.
>
> **Original status line: PLAN ONLY, for owner review. NO IMPLEMENTATION AUTHORISED.** No migration, SQL, test, Prisma schema, application code or other implementation file exists or is authorised. This document consolidates the first plan, Revision 1, Revision 2 and the owner's decisions of 2026-12-02 20:11; where they differ, **this document governs**. Written by the agent that built 1C-5/1C-5b: unreviewed by anyone independent.
>
> **Update 2026-12-03 (documentation only), after the owner's rulings of 00:17 and the instruction of 00:48:** D-16 is ruled **A**, D-17 **yes**, D-18 **direct insertion**, 17a **defer the capacity column**. Migration number 0021 is no longer available: it was used by 1C-7 (`0021_core_file_objects.sql`, accepted as built). This plan therefore refers to the **next free migration number, 0022 at the time of writing, confirmed again at authorisation**; test files likewise move after 56. **D-6 stays open and X/Z/W stays open. 1C-6 may not start until D-6 is settled and the owner gives a new explicit authorisation.** Where an older line below says 0021 or test 56/57, read this update.
> **Evidence classes:** (L) executed locally; (F) read from a repository file; (N) not verified.

## 1. Owner decisions incorporated

| # | Decision (owner, 2026-12-02 20:11) | Effect on the plan |
|---|---|---|
| D-5b | No arbitrary hierarchy depth limit; cycle prevention and concurrency protection mandatory | No depth cap. Cycle check walks with visited-set; branch-keyed advisory lock; real opposing-update tests |
| D-9b | No fixed booking-window policy without a documented requirement | Not adopted |
| D-9c | Finite timestamp bounds, plus `ends_at > starts_at` | CHECKs `isfinite(starts_at)`, `isfinite(ends_at)`, `ends_at > starts_at` |
| D-11 | `supersedes_hold_id` deferred | Not added in 1C-6 |
| D-14 | R3 and one extra SECURITY DEFINER release function, as a documented S05 exception | Conditional approval of the design and exception, **not** of writing the function now; conditions in section 4. **SUPERSEDED 2026-12-03 02:17: the owner accepted the mechanism as built (guarded UPDATE plus `resource.hold.release` check, no definer function); see the alignment note at the top** |
| Audit | Ordinary `audit_log` events by triggers for resource changes; hold release as a dedicated `security.*` event in the same transaction; `person_operation_audit()` is **not** replaced again | Section 5 |
| D-15 | Trusted actor mandatory, fail closed; `assume_actor` in tests proves nothing about production identity | Section 5.3 |
| D-16 | **Ruled A by the owner, 2026-12-03 00:17**: all ancestors must be ACTIVE for a child hold | Section 2, adopted |
| D-17 | **Ruled yes, 2026-12-03 00:17**: add `resource.hold.release`, assigned to no default system role | Section 4, adopted |
| D-18 | **Ruled, 2026-12-03 00:17**: direct insertion under a verified trusted actor identity, standard audit triggers, **no additional SECURITY DEFINER function** | Section 5, adopted |
| 17a | **Ruled defer, 2026-12-03 00:17**: the capacity column moves to D13 in 1E, through a later forward-only migration if required | Section 3: `capacity` removed from 1C-6 |
| D-6 | Conditional on the production PostgreSQL host and verified extension permission | Section 8, **still open**; owner postponed the host check (00:42); plan in `docs/ops/D6-HOST-VERIFICATION-PLAN.md` |
| X / Z / W | Release enforcement between D13 and D24 | **Open**, no ruling; not needed before 1C-6, needed before release is enabled in 1E |

Also standing: no 24 h maximum (withdrawn), no past-date rejection (withdrawn), past-dated and imported holds are not blocked by the database.

## 2. D-16: what a parent is, and how ancestor status affects child holds

**What the documents say (F):** a Resource is "anything bookable (room, court, trainer slot, equipment)" (`C-glossary.md`); D24 owns "Resource (room, court, locker, zone)" (`D-data-ownership-matrix.md`). **No document defines `parent_id`, defines a hierarchy, or describes an organisational-only grouping.** The distinction the owner draws (a bookable parent such as a pool, versus a grouping such as a block of courts) is **not documented anywhere**, so it must be ruled, not inferred.

**The two meanings of "parent":**
- **Operational parent:** a real resource that is itself bookable (a pool with lanes). Its state constrains children: a closed pool means closed lanes.
- **Organisational parent:** only a grouping label (a group containing several courts). It is not booked, and its state says nothing about the courts.

**Options for 1C-6:**

| | A: every parent is operational | B: every parent is organisational (my first suggestion) | C: explicit attribute per resource |
|---|---|---|---|
| Rule for a hold on resource R | R **and every ancestor** must be ACTIVE | only R must be ACTIVE | new column (for example `is_bookable`, and which parents gate children) decides |
| New column | none | none | yes, with CHECKs and tests |
| Consistent with "anything bookable" (F) | yes: every resource may take holds | yes | yes |
| Risk | a deactivated grouping also blocks its courts (restrictive, easy to see and fix) | a lane can be held while its pool is closed (silent, caught only by D13 in 1E) | scope grows; needs a documented requirement that does not exist yet |
| Later change | can be **relaxed** with a flag without invalidating existing holds | can be **tightened** only by auditing holds already taken | n/a |

**Recommendation was A, and the owner ruled A (2026-12-03 00:17).** Restrict first, because loosening later is safe and tightening later is not; it needs no new column; it matches the glossary. Organisational-only groupings, when a requirement documents them, become a flag in a later dose (C). The rules below are therefore the plan, not a proposal.

**Rules under A, with their invariant:**
- **INV-H:** every ACTIVE hold with `ends_at > now()` belongs to a resource that is ACTIVE and whose ancestors are all ACTIVE. Holds already in the past are history and exempt.
- Hold insert: the resource and all ancestors must be ACTIVE (checked after the locks of section 6).
- INACTIVE/ARCHIVED of any resource is refused while **it or any descendant** has a future ACTIVE hold (extends D-12).
- Reparenting a resource whose subtree has a future ACTIVE hold is refused if the new ancestor chain is not all ACTIVE.
- Parent and child may hold **independently** (D-13): the exclusion constraint compares `resource_id` for equality, so a hold on a pool does not stop a hold on one of its lanes. That conflict is D13's check (CAP-D13-03, 1E). 1C-6 tests prove the independence as documented behaviour, not as a guarantee.

## 3. Final scope (unchanged except where stated)

Schema `core`, tenant tables: `tenant_id` first column, composite foreign keys, `uuid_v7` keys, text + CHECK enums, `timestamptz`, FORCE RLS with `tenant_isolation` and `platform_admin_all`, no DELETE. All roles are `NOBYPASSRLS` (F, `0001_roles.sql`), so FORCE RLS binds the definer function too.

- **`core.resources`:** `branch_id` NOT NULL; `parent_id` nullable (composite self FK, same branch, no cycle, **no depth cap**); `resource_type` in ROOM, ZONE, COURT, POOL, OTHER (no LOCKER, M-14); `code` unique per branch; `name_ar`/`name_en`; **no `capacity` column (17a, ruled defer: it comes with D13 in 1E through a later forward-only migration if required)**; `status` in ACTIVE, INACTIVE, ARCHIVED; `archived_at`; timestamps. `tenant_id`, `branch_id`, `parent_id` and `code` immutable after insert.
- **`core.resource_holds`:** `resource_id` (composite FK); `starts_at`, `ends_at`; `status` in ACTIVE, RELEASED; `released_at`; `release_reason`; timestamps. CHECKs: `ends_at > starts_at`, both finite, release fields set together and only for RELEASED. **`EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'ACTIVE')`**. No owner, holder, Person, `created_by` or `supersedes_hold_id` column.
- **Out of scope:** equipment, maintenance, closures (1E-11), lockers, towels, rentals, class scheduling, bookings, booking rules, opening hours, recurrence, hold expiry, any endpoint or UI, any Person or User link.
- **Person registry:** neither table references Person. No registry row, no new MERGE_BLOCKING table, PR-2 expects no new soft-reference line (every uuid column has a foreign key). `core.employees` stays MERGE_BLOCKING; Person merge/unmerge stays NOT PRODUCTION-ENABLED.

## 4. D-14: the trusted release path (R3)

> **SUPERSEDED (2026-12-03 02:17 owner ruling): the text of this section describes the plan as it stood and is kept for the record. What exists is a guarded UPDATE, not a definer function.** Built mechanism: `app_runtime` holds column-level UPDATE on `status`, `released_at`, `release_reason` of `core.resource_holds` only; `core.resource_holds_guard()` (SECURITY INVOKER) allows only ACTIVE to RELEASED, keeps every other column immutable, requires a verified actor (`core.current_actor_id()`) and `core.has_permission(actor, 'resource.hold.release', branch_of_resource)`, and skips the actor and permission checks only for `app_migrator`; tenant isolation is by FORCE RLS (a hold of another tenant is invisible, so the UPDATE affects zero rows); an already RELEASED hold is refused (SQLSTATE 23000); the permission is assigned to no system role (D-17). Audit uses the standard `core.person_operation_audit()` trigger with the label `resource_hold`, in the same transaction as the UPDATE; the security event is named `security.resource_hold.released` (not `.release`) and an induced audit failure fails the release and leaves the hold ACTIVE (RC-06g and RC-06h, the plan's RR-9). Tests: RC-04 (release, permission in the branch), RC-06 (audit) and the closure-patch RC-09 in `db/tests/57_resource_core.sql`, RC-01f (no SECURITY DEFINER function) and RC-01h (no system role holds the permission).

**Approved by the owner in design and as a documented S05 exception, not as permission to write it now.** (Historical; see the note above.)

- The runtime role has **no UPDATE** privilege on `core.resource_holds`; a BEFORE UPDATE guard additionally allows only the transition ACTIVE to RELEASED, only when `current_user = 'app_migrator'` (that is, from the definer function), and keeps every other column immutable. A direct `INSERT` must create `status = 'ACTIVE'` with no release fields.
- **One new function** `core.release_resource_hold(p_hold uuid, p_reason text, p_correlation uuid DEFAULT NULL)`, `SECURITY DEFINER`, owner `app_migrator`, `SET search_path = pg_catalog, pg_temp`, **no dynamic SQL**, `REVOKE ALL ... FROM PUBLIC`, `GRANT EXECUTE` only to `app_runtime`. S05 pin changes from six to seven functions, with the exception, its reason, its limits and its tests written in `docs/phase-1c/RESOURCE-CORE.md` (the repository's S05 rule and its test are changed deliberately, as 0017 did).
- **The function checks, in this order:** tenant context present; `core.current_actor_id()` not null (verified actor, fail closed); the hold exists **in the caller's tenant** (explicit predicate plus FORCE RLS); lock resource then hold (section 6); status is ACTIVE (an already RELEASED hold is an error, never a silent success and never reactivated); reason matches a format CHECK (`^[A-Z_]{3,40}$`, the list of reasons owned by D13, not frozen in D24); the caller holds the release permission **in the resource's branch** (D-17 below). It then updates the row and writes the audit row (section 5). It never reads a tenant or actor from its arguments.
- **No tenant or branch bypass:** every statement is bound to `core.current_tenant_id()`, the function takes no tenant argument, FORCE RLS still applies to its owner (NOBYPASSRLS), and the branch permission check uses the existing `core.has_permission(user, code, branch)` (F, `0007`).
- **1E:** D13 verifies the hold-to-session association and the actor's permission, then calls this function; once that exists, `EXECUTE` is revoked from `app_runtime` for the D24 function and D13's wrapper becomes the only caller. Until then any verified actor with the permission can release any hold of the tenant in that branch (limit, section 12).

**D-17 (ruled yes by the owner, 2026-12-03 00:17; the text below is the adopted design): a release permission.** The owner's condition "do not bypass branch permissions" is only meaningful if a permission exists. Today none does (Revision 2 agreed no codes in 1C-6 for resources). Recommendation: **add exactly one code, `resource.hold.release`**, seeded in the catalogue (precedent: `0013` added `person.merge`), assigned to **no system role** in 1C-6 (tenants assign it through role administration). Consequences: the catalogue-count tests change by one; the function is uncallable until a role holds the code, which matches the fact that no issuer exists. If the owner refuses, the function enforces tenant and verified actor only, and the branch gap is stated as open.

## 5. Audit

1. **Resources and holds (ordinary events):** AFTER triggers (`SECURITY INVOKER`) write ordinary `core.audit_log` rows: `resource.create`, `resource.update`, `resource.status_change`, `resource_hold.create`, with actor from `core.current_actor_id()`, `details` holding old and new values, `branch_id` of the resource. The runtime role may insert into `audit_log` (F, `0005`), so these rows are not tamper-evident against a runtime session writing its own ordinary rows; that is the limit of option (C) the owner chose.
2. **Hold release (security event):** the definer function writes `security.resource_hold.release` (the `security.*` namespace is writable only when `current_user = 'app_migrator'`, F `0017`; no change to `audit_log_protect_security` is needed). Details: verified actor, tenant, resource id, hold id, previous and new status, reason, correlation id when supplied. **Same transaction as the update; there is no exception handler around the insert, so if the audit insert fails the release rolls back and the hold stays ACTIVE.** A test induces an audit failure and proves it (section 9, RR-9).
3. **D-15 and the test/production split:** hold creation, hold release and resource create/update/status changes all require a verified actor and fail closed when `core.current_actor_id()` is null; only `app_migrator` (maintenance and migrations) is exempt, and that exemption is stated. Tests use `core.assume_actor` with a test key, as the existing suites do. An `actor_id` taken from a request is never trusted, and `assume_actor` passing proves nothing about the production issuer, which does not exist (F-5 application half open, `ACTOR-TRUST-BOUNDARY.md` limit 7). **Resource operations are not enabled in a real environment before the issuer exists and the needed part of F-5 is closed.**
4. `core.person_operation_audit()` is not touched, and no third replacement is made.

**D-18 (ruled by the owner, 2026-12-03 00:17: direct insertion under a verified trusted actor identity with standard audit triggers, no additional SECURITY DEFINER function):** hold creation is a direct runtime `INSERT` with a verified actor and an ordinary audit event, not a second definer function. No further S05 exception; D13 wraps creation in 1E. Risk named: a runtime session of the tenant can claim slots (denial of a slot, not release of someone else's hold).

## 6. Lock protocols (exact), to be proven by real multi-session tests

All code paths take locks **resource row first, then holds**, shares before exclusives, and a statement that touches several resources orders them by `id`.
1. **Hold insert (BEFORE INSERT):** `SELECT ... FROM core.resources WHERE tenant_id = NEW.tenant_id AND id = NEW.resource_id FOR SHARE`, then each ancestor `FOR SHARE` (ordered by `id`); re-check `status = 'ACTIVE'` for all of them after the locks (READ COMMITTED re-reads the row once the lock is granted). `FOR SHARE`, not the foreign key's `FOR KEY SHARE`, because the latter does not conflict with a status update.
2. **Status change to INACTIVE/ARCHIVED (BEFORE UPDATE OF status):** the row is already exclusively locked; then `EXISTS` an ACTIVE hold with `ends_at > now()` on the resource **or any descendant**; refuse with a named error. Descendants are found by a recursive walk under the same branch advisory lock as reparenting.
3. **Reparent / cycle prevention:** `pg_advisory_xact_lock` keyed on the branch, then lock the row, walk ancestors with a visited set, then write; reparent into a non-ACTIVE chain is refused when the subtree has future ACTIVE holds.
4. **Release:** lock the resource `FOR SHARE`, then the hold `FOR UPDATE`, re-check ACTIVE.
5. **Reschedule (one transaction):** share-lock the resource, release the old hold through the function, insert the new hold; if the insert fails with `23P01` the transaction rolls back and the old hold is still ACTIVE.
6. **Assumptions to state in the test header and prove in CI:** READ COMMITTED isolation (under REPEATABLE READ the same races appear as serialization failures); `now()` is the transaction start time, so tests use fixed past and future ranges, not ranges near "now".

## 7. Planned artefacts (none created)

| Area | Planned change |
|---|---|
| Migration | **exactly one**, `db/migrations/<next free number, 0022 at the time of writing>_core_resource_core.sql`: `btree_gist` (in `public`), both tables (no capacity column), guards, RLS, grants, triggers, the release function, the one permission code `resource.hold.release` (D-17 ruled yes). 0001 to 0021 byte-for-byte |
| Single-session tests | `db/tests/57_resource_core.sql` (56 is taken by 1C-7), IDs `RC-*` |
| Multi-session tests | `db/tests/58_resource_overlap_concurrency.sh`, IDs `RO-*`, `RH-*`, `RS-*`, `RR-*`, direct connection (`ADMIN_PORT`), pattern of test 55 |
| Existing test files adjusted | S05 (six to seven definer functions, owner and `search_path` checks kept), permission-catalogue count tests, S03 allow-list if any new table needs it; each change listed in the report |
| PG-05 | `unmodelled_inventory.sql`: new kind `exclusion` from `pg_constraint` with `contype = 'x'` and `pg_get_constraintdef(oid)` (name and exact definition pinned), the GiST index stays as its own pinned line; `unmodelled-objects.expected`, `unmodelled-coverage.map`, `sql-authoritative-constraints.expected` |
| Prisma | models `Resource`, `ResourceHold` for typed access only; no Prisma migration; the exclusion constraint has no schema representation; the Prisma diff is **observed in the first CI run**, each line then read and explained before `prisma-diff-allowed.expected` is extended. **No compatibility claimed before that run** (N) |
| Runner | `db/run_tests.sh` prints a per-file summary and the per-assertion lines of the two new 1C-6 tests (57 and 58); new `db/ci/required-test-ids.expected` fails CI if a required ID is absent from any run |
| Docs | `docs/phase-1c/RESOURCE-CORE.md` (includes the S05 exception record and the statement that capacity is deferred to D13), `PROJECT-LOG.md`, `ACCEPTANCE-GATE.md`, ADR-24 status fix |

## 8. D-6: `btree_gist` and the production host

- **Evidence now (L):** locally the non-superuser `app_migrator` created `btree_gist` (rolled-back transaction); installed in `public` it adds no function to `core`; the overlap, adjacency, other-resource and released-slot behaviours were observed.
- **Not verified (N):** the CI service container, and the production host.
- **Status 2026-12-03:** still open. One probe on a throwaway Aiven free-plan service (PostgreSQL 18.7) installed `btree_gist` and showed the overlap behaviour; GRANT, SECURITY DEFINER and PgBouncer were not tested there, and it is not the production host. The owner postponed the host check (00:42). The checks H-1 to H-8 are written in `docs/ops/D6-HOST-VERIFICATION-PLAN.md`; on 2026-12-03 they were run on a local scratch PostgreSQL 16.15 (LOCAL ONLY): H-1 to H-4, H-6 (direct) and H-8 passed, H-5 partial, H-7 NOT RUN (no PgBouncer). No production host was checked, so D-6 stays open.
- **Open question for the owner:** is production PostgreSQL a server you run yourself (a VPS) or a managed cloud service, and which provider? Managed services restrict extensions for non-superusers; `btree_gist` is commonly allowed, but that is general knowledge, not verified here.
- **Procedure:** the first CI run of the migration is the CI proof. If the extension cannot be installed there, work stops and is reported; nothing is merged on the assumption that it works. **D-6 stays conditional until the host is known and extension permission is verified there.**

## 9. Test inventory (all to be written only after authorisation)

- **Overlap (`RO-*`, real sessions):** two simultaneous overlapping inserts (one commits, the other `23P01`; or both succeed if the first rolls back); N sessions on one slot; adjacent holds never block; different resources and tenants never block each other; released slot reusable; exclusion constraint definition pinned.
- **Hierarchy (`RH-*`):** opposing parent updates (A under B, B under A) and a three-resource ring: exactly one commits, no cycle remains; parent hold then child hold, child then parent, two children: all succeed (documented independence); hold on a child with an inactive middle ancestor refused; ancestor deactivation with a child's future hold refused; both orderings of child hold insert versus ancestor deactivation; reparent into a non-ACTIVE chain refused when holds exist.
- **Status (`RS-*`):** hold insert versus deactivate, and versus archive, **both orderings** in two sessions, re-check after the lock; two simultaneous status changes; behaviour with future versus past ACTIVE holds.
- **Release (`RR-*`):** runtime has no direct UPDATE (privilege error); a direct UPDATE as any other role is rejected by the guard; ACTIVE to RELEASED only, no reactivation, no second release; no verified actor refuses; wrong tenant cannot see or release; a caller without the release permission in the resource's branch refused; `security.resource_hold.release` row has every required field; **induced audit failure rolls the release back (RR-9)**; reschedule atomicity with an induced `23P01`; two sessions releasing the same hold: one succeeds, one gets the already-released error.
- **Structure and security:** S05 pin with the seventh function (owner, `search_path`, no dynamic SQL, EXECUTE only to `app_runtime`); no other new definer function; RLS forced on both tables; cross-tenant read and write denied; `core.resources` has no `capacity` column (17a); the permission catalogue gains exactly `resource.hold.release` and no system role holds it.

## 10. CI evidence required before any acceptance claim

Direct, pool-1 and pool-2 reported **separately**, each with the run id and the log lines read. Per-test `TEST-FILE <name> pass=<n> fail=<n>` lines and every required ID present (`required-test-ids.expected`); no reliance on the aggregate assertion count. **Limit stated up front:** test 57 uses the direct connection for barrier control, so its three runs add no PgBouncer evidence; pooled evidence for the new tables comes from the single-session test 56.

## 11. Acceptance criteria

1. Exactly one new migration; 0001 to 0021 byte-identical (`git diff --name-status`).
2. Overlapping ACTIVE holds on one resource never both commit under real simultaneous sessions; adjacency, other resources, other tenants and released slots behave as in section 9.
3. INV-H holds under every tested ordering; both orderings of hold insert versus status change pass, with re-check after the lock.
4. No cycle can be created by opposing concurrent parent changes.
5. Release only through the function, one-way, with a verified actor, in the right tenant and branch, audited in the same transaction, rolling back if the audit fails.
6. Exactly seven `SECURITY DEFINER` functions, all pinned; no replacement of `person_operation_audit()`.
7. PG-05 inventory equals the pinned list including the `exclusion` kind; `prisma validate/generate` pass; the Prisma diff shows only lines that were read and explained.
8. SQL suite passes direct, pool 1 and pool 2, with counts reported as counted, not predicted.
9. PR-1 and PR-2 pass with no new registry row and no new soft-reference line, or each such line is explained.
10. The evidence report separates (1) executed locally, (2) executed in CI logs, (3) reported but not reproduced, (4) not verified; a defect found by a test stops the work and is reported.

## 12. Limits and risks, stated plainly

- With no owner column, D24 alone cannot check that a release comes from the owning session; until D13 (1E), any verified actor holding the release permission in the branch can release any hold there.
- Nothing can be created or released in a real deployment until the identity issuer exists (F-5 application half).
- Ordinary audit rows can be written by any runtime session; only the release event is tamper-evident.
- `btree_gist` is proven only locally; the Prisma diff is unknown until CI.
- The agent that plans also builds and reviews; independent review is the owner's control.

## 13. Still needed from the owner before authorisation

Settled by the owner on 2026-12-03 00:17: D-16 (A), D-17 (yes), D-18 (direct insertion), 17a (defer). Still needed:

1. **D-6:** the production PostgreSQL host (VPS or managed service, and which), region, version, and the checks of `docs/ops/D6-HOST-VERIFICATION-PLAN.md` run on it.
2. The formal, separate authorisation to write the 1C-6 migration and its tests, **after** item 1 is settled. The migration number is confirmed then.
3. X/Z/W is **not** needed before 1C-6; it is needed before release is enabled in 1E.

## 14. Unchanged

Migrations 0001 to 0021 (0021 is 1C-7); no 1C-6 migration; no 1C-6 tests, SQL, Prisma schema or code. Open: PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 (application half). Person merge/unmerge NOT PRODUCTION-ENABLED; `core.employees` (any status) MERGE_BLOCKING. Independent review of 1C-5b not evidenced. Status line "PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING". No 1C-7.
