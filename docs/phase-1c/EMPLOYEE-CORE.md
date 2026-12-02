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
- `core.person_merge_blockers(tenant, person) RETURNS text[]` (SECURITY INVOKER) lists the registered tables that hold a live record for the person.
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
