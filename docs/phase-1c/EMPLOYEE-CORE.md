# Phase 1C-5: Employee Core and Department Scope

Authorised by the owner on 2026-12-02 02:15 ("BEGIN PHASE 1C-5 ONLY (EMPLOYEE CORE & DEPARTMENT SCOPE)"). Migrations `0018` and `0019`, forward only; `0001` to `0017` are untouched.
Tests: `db/tests/54_employee_core.sql` (ids `EC-*`). Status: **delivered for review, not accepted.**

## Owner decisions applied

| Id | Decision | What was built |
|---|---|---|
| D-1 | **Approved.** Extend `scope_kind` to `DEPARTMENT`; enforce tenant isolation and valid tenant/branch boundaries; positive and negative tests. Department assignment must agree with the branches the user is authorised for. | Migration `0019` (below). |
| D-2 | **Deferred.** The User to Person link stays outside 1C-5. | Not built. No column or table links a staff user to an employee. |
| D-3 | **Deferred.** No salary, contract, shift, leave or payroll tables. | Not built. `positions` carries a title only, no pay data. |
| D-4 | **Reject by default.** Register `core.employees` in `person_relationship_registry` with a policy blocking automatic merge and unmerge whenever an employee record exists, until a dedicated domain handler is built and authorised. | New classification `MERGE_BLOCKING` (below). |

## Migration 0018: Employee Core

| Table | Purpose | Notes |
|---|---|---|
| `core.departments` | Departments of a tenant | Optional branch, optional parent. Unique `(tenant_id, code)`. Code, branch and parent are fixed after creation; archive and recreate instead. |
| `core.positions` | Job titles | No pay data (D-3). Unique `(tenant_id, code)`. |
| `core.employees` | One record per employment of a Person | `employee_no` assigned by the database (sequence-backed, per tenant); a caller-supplied number is refused. At most one live (not TERMINATED) record per person per tenant (partial unique index). Dates are checked (`terminated_on` not before `hire_date`; terminated rows need a date and a reason). Termination is soft; a TERMINATED record is final and a rehire is a new record with a new number. |
| `core.employee_branch_assignments` | Branches an employee works in, with dates | At most one live assignment per employee and branch (partial unique index). |

Common to all four: FORCE row-level security with a `tenant_isolation` policy, tenant-scoped composite foreign keys, `updated_at` touch triggers, a trigger that makes `tenant_id` immutable, column-level grants for `app_runtime`, no access for `platform_admin`, and F-5 audit triggers: every change writes a `security.*` audit row naming the verified actor when one was established in the transaction, otherwise SYSTEM. No new SECURITY DEFINER function was added (the set of six is unchanged, S05).

### D-4: employee records block Person merge and unmerge

- `person_relationship_registry` gains the classification `MERGE_BLOCKING`; `core.employees.person_id` is registered with it.
- `core.person_merge_blockers(tenant, person) RETURNS text[]` (SECURITY INVOKER) lists the registered tables that hold a record for the person.
- **Binding owner ruling (1C-5b, 2026-12-02): any employee record (active, on leave, or terminated) blocks automatic Person merge/unmerge.** A TERMINATED historical record blocks exactly like a live one (test `EC-09f`). The earlier wording "live record" in this document and in `PERSON-RELATIONSHIP-REGISTRY.md` is replaced by this sentence; the blocking was never weakened and no employee-domain handler was built.
- Guard triggers refuse, with a clear message, proposing, approving, executing and unmerging a merge when either person has a blocker, on `person_merge_operations`, `person_unmerge_operations`, `person_merges`, and when a MERGED person would be reactivated.
- Nothing is repointed automatically. A dedicated domain handler for employees does not exist and is **not authorised**; until it is, any Person with an employee record cannot be merged. Person merge and unmerge remain **NOT PRODUCTION-ENABLED** (F-5 application half is open).

## Migration 0019: Department scope (D-1)

- `role_assignments.scope_kind` accepts `DEPARTMENT` in addition to `TENANT` and `BRANCHES`.
- New table `core.role_assignment_departments(tenant_id, assignment_id, department_id)`, the counterpart of `role_assignment_branches`. Tenant-scoped foreign keys to the assignment and to the department; FORCE RLS; `platform_admin` read policy as for the branch table; the runtime role has SELECT and INSERT only.
- Coverage rules (`core.has_permission_in_department`):
  - a TENANT assignment covers every department of the tenant;
  - a BRANCHES assignment covers a department only if the department's branch is among the assignment's branches (a tenant-wide department, with no branch, is **not** covered);
  - a DEPARTMENT assignment covers only the listed departments.
- The owner's note (a department assignment must agree with the branches the user is authorised for) is met by authority, not by a new branch column: whoever proposes, approves or revokes a DEPARTMENT assignment must hold the permission over **every** department of it, and a branch-scoped holder covers a department only through that department's branch. So nobody can hand out a department scope wider than their own. A department of another tenant cannot be named (composite foreign key and RLS). Only ACTIVE departments can be named. There is no inheritance down the department tree in V1 (a parent does not cover its children).
- Sensitive roles cannot take DEPARTMENT scope. Activation needs at least one department. Departments can only be added while the assignment is PENDING. `holds_for_assignment` was extended so that the proposer, approver and revoker must hold the permission over every department of the assignment (no privilege escalation).
- The three-argument `core.has_permission` is **unchanged** and denies DEPARTMENT scope. Only the new department-aware function answers department-level questions, so existing callers cannot widen their access by accident.

## Migration 0020: Remediation patch 1C-5b (owner authorisation of 2026-12-02 06:05)

One forward-only migration, `db/migrations/0020_core_1c5_remediation.sql`. Migrations 0001 to 0019 are untouched. It answers the independent acceptance review of 1C-5 (a self-review: the same agent wrote 1C-5 and reviewed it).

### 1. Finding 1 (High): a department or branch added while the assignment is being activated escaped the approver's authority check
- **Cause, reproduced with two real sessions before the fix:** the activation UPDATE holds a "no key update" tuple lock on the assignment row; the foreign-key check of the scope-row INSERT takes only `FOR KEY SHARE` on that row, which does not conflict; the scope-table guards read the parent without a lock. So both ran in parallel and the assignment became ACTIVE with a department nobody had approved.
- **Lock protocol (the fixed order, the same for departments and branches):**
  1. the **parent** `core.role_assignments` row, `FOR UPDATE`, taken explicitly (the foreign-key lock is not relied on);
  2. the scope rows (departments or branches) the assignment names, `ORDER BY id`, `FOR SHARE`;
  3. the **role** row, `FOR SHARE` (activation only).
- **Insert path** (`role_assignment_departments_guard`, `role_assignment_branches_guard`, both `CREATE OR REPLACE` in 0020): lock 1, then validate (parent PENDING and of the right scope kind), then lock the one scope row it names (`FOR SHARE`).
- **Activation path:** a new BEFORE UPDATE trigger `role_assignments_a_scope_lock` (function `core.role_assignments_scope_lock()`, SECURITY INVOKER, `WHEN OLD.status = 'PENDING' AND NEW.status <> 'PENDING'`) takes locks 1 to 3 and nothing else. PostgreSQL fires BEFORE ROW triggers in name order, so `role_assignments_a_scope_lock` runs before `role_assignments_department_guard` and `role_assignments_guard`, which read the scope rows and judge authority. Those guards are unchanged and now see a complete, stable set: no cached copy, the set is re-read after the lock (each statement of a volatile plpgsql function takes a fresh READ COMMITTED snapshot, so it sees what the other session committed while this one waited).
- **Why it serialises:** the parent lock is exclusive per assignment, so an insert and an activation for the same assignment cannot overlap. The scope rows take only `FOR SHARE`, which does not conflict with each other. Deadlock risk: every path takes the parent first, then scope rows in `id` order, then the role; a cycle would need two transactions to take these in opposite order, which no path does.
- **1.4 review of `core.holds_role_permissions` for DEPARTMENT scope (no change needed, none made):** it loops over the permissions of the role and calls `holds_for_assignment`, which for a DEPARTMENT assignment requires the permission over **every** department through `has_permission_in_department`. Tests `EC-12h` to `EC-12o`: a manager of branch A1 holds DA but not DB nor the whole-tenant department; one department outside the holder's authority fails the whole set; a whole-tenant holder covers all; a department-scoped holder never widens to the tenant or to another department; the three-argument `has_permission` is unchanged and still denies DEPARTMENT. Sensitive-role restrictions are unchanged (a sensitive role cannot take DEPARTMENT scope, `EC-10p`).
- **Real two-session proof:** `db/tests/55_scope_lock_concurrency.sh`, ids `LK-D*` (departments) and `LK-C*` (branches); see "Concurrency methodology" below.

### 2. Finding 3: `core.person_operation_audit()` (replaced in 0018 without a listed approval; the owner approved it retroactively on 2026-12-02)
Read from the real database, not from the migration text:
- signature: `core.person_operation_audit() RETURNS trigger` (no arguments, no defaults; `LANGUAGE plpgsql`, volatile); it reads its parameters from the trigger call: `TG_ARGV[0]` = the entity name (`person_merge_operation`, `person_unmerge_operation`, `department`, `position`, `employee`, `employee_branch_assignment`), `TG_ARGV[1]` = optional, the event word used for an INSERT (`'created'`); when it is absent an INSERT is written as `proposed`, as before 0018 (the person merge operations);
- owner: `app_migrator`; `SECURITY DEFINER`; `search_path = pg_catalog, pg_temp`; ACL `{app_migrator=X/app_migrator}`, so neither PUBLIC nor `app_runtime` can call it; it runs only as a trigger (`EC-12e`, `EC-12f`);
- purpose of `TG_ARGV[1]`: lets the four 1C-5 tables write `security.<entity>.created` for an INSERT without a second function; every other caller is unchanged;
- history: created in 0017 (F-5), replaced in 0018 (adds `TG_ARGV[1]`) and again in 0020 (adds `old_value` and `new_value`, below); the count of SECURITY DEFINER functions in `core` stays six (`EC-12g`, S05/EC-01h). No other F-5 object changed.
- **Owner confirmation: the owner retroactively approves the 0018 `CREATE OR REPLACE` of this function (2026-12-02, in the 1C-5b authorisation).**

### 3. Findings 4 and 5: audit payloads and concurrency
- `security.employee.*` and `security.employee_branch_assignment.*` rows now carry `old_value` and `new_value` in `details`. Event names are unchanged. Audited columns: employee `status`, `primary_branch_id`, `department_id`, `position_id`; branch assignment `status`, `ended_on`. On an INSERT `old_value` is JSON `null` and `new_value` holds every audited column; on an UPDATE both hold only the columns that changed. A value that becomes or stops being NULL appears as JSON `null` (the key is present). Not exposed: the termination reason, names, dates of birth or any free text (`EC-13i`). Departments and positions write exactly what they wrote before (`EC-13j`). Tests: `EC-13a` to `EC-13k`.
- **Second defect found by the new concurrency tests (not in the review):** a Person merge proposal and a hire of the same Person could both commit when run at the same moment. The hire guard (0018) locked the person row `FOR SHARE` and then looked for an open operation; the merge-side guards read `core.employees` without any lock, so neither side saw the other's uncommitted row. Before the fix test `EK-3` failed in 7 of 8 simultaneous rounds and in both fixed orderings (the proposal and the employee record were both committed). Fix in 0020: `person_merge_block_guard()` and `persons_reactivation_block_guard()` take `FOR NO KEY UPDATE` on the Person row(s) (by `id`) **before** looking for blockers. That conflicts with the hire's `FOR SHARE`, so one side waits and then sees the other's commit. The blocking policy itself is unchanged: any employee record blocks, a record already inside an open operation blocks the hire.

### Concurrency methodology (`db/tests/55_scope_lock_concurrency.sh`)
- Every session is its **own `psql` process** and its own PostgreSQL backend, running as `app_runtime`, in a real committed transaction. Not a single-connection test.
- It connects **directly** to PostgreSQL (`ADMIN_PORT`), never through PgBouncer: with a server pool of 1 the pooler queues the second client and a lock wait could not be observed. The suite is therefore run once, in the direct step; the pooled steps of CI execute the same file, still direct for this script.
- Timing is not guessed: one backend holds an advisory lock as a barrier, and `pg_stat_activity` (`wait_event_type = 'Lock'`) is polled with a bounded timeout to prove which session is blocked behind which. Each case then checks the finished processes, the committed rows, and the effective permissions (`has_permission_in_department`, `has_permission`).
- Cases: department and branch scope, each in three orderings (the activation holds the lock first and the late insert must wait and be refused; the insert commits first and the activation must refuse; the insert is in flight when the activation starts and the activation must wait, then refuse). Eighteen sessions hiring at once in two tenants (distinct, gap-free `employee_no` per tenant). Four rounds of the same Person hired twice at once (exactly one wins, the loser gets `employees_one_live_per_person_uq`, no partial state, rolled-back numbers are not consumed). A merge proposal against a hire in both orderings, eight simultaneous rounds, and an approval in flight against a hire.
- The harness removes its processes, advisory locks and temporary files in an `EXIT` trap even when a step fails or times out. Committed rows stay in the throwaway test database (the audit log is append-only).
- Single-session SQL tests are not claimed as concurrency coverage.

## Existing tests changed on purpose (documented, not hidden)

| Test | File | Before | Now | Why |
|---|---|---|---|---|
| `PM-10a` | `db/tests/49_person_merge.sql` | 0 REPOINTABLE, 8 IMMUTABLE_HISTORICAL, 8 total | 0 REPOINTABLE, 8 IMMUTABLE_HISTORICAL, **1 MERGE_BLOCKING, 9 total** | The registry gained one row (`core.employees`). |
| `PM-10o` | same | `count(*) = 8` | `count(*) = 9` | Same reason. |

Both carry a `CHANGED in 1C-5` comment in the file. No other existing test was modified.

## PG-05 and review pins updated

`db/ci/unmodelled-objects.expected` (541 lines), `db/ci/unmodelled-coverage.map` (86 EC entries added), `db/ci/sql-authoritative-constraints.expected` (29 lines: 17 optional composite foreign keys, 12 partial unique indexes), `db/ci/prisma-diff-allowed.expected` (four new `DropForeignKey` entries: `departments_tenant_id_branch_id_fkey`, `departments_tenant_id_parent_id_fkey`, `employees_tenant_id_department_id_fkey`, `employees_tenant_id_position_id_fkey`), `docs/phase-1c/PRISMA-SQL-REPRESENTATION-GAPS.md`. `prisma/schema.prisma` mirrors the five new tables; the SQL migrations remain the source of truth (ADR-29).

## Limits (stated, not hidden)

- No permission code exists for employee work (the 11-code catalogue is unchanged). Like the Person tables, the database isolates the tenant and enforces invariants; the application must authorise the caller first (Phase 2).
- "This staff user is that employee" is unknown to the database (D-2 deferred).
- No salary, contract, shift, leave or payroll data (D-3 deferred).
- A department cannot be moved or re-parented after creation.
- No domain handler exists for employees, so employees cannot be merged or unmerged by any route (D-4).
- The Prisma side could not be run locally (no network for Prisma); the predicted `prisma migrate diff` output is unverified until CI.
- Not independently reviewed; no external review was run.

## Still open (unchanged by 1C-5)

PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4 and the application half of F-5. Person merge and unmerge: NOT PRODUCTION-ENABLED. Phase 1B status line unchanged: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING.
