# Prisma / SQL representation gaps (Phase 1C-4 review remediation, item 4)

Status: documentation of what already exists. Nothing here was removed or weakened to make Prisma validation pass.

## Rule (ADR-29)

The SQL migrations in `db/migrations/` are the source of truth. `prisma/schema.prisma` mirrors what Prisma can express.
Where Prisma cannot express a constraint, **the SQL constraint stays and is authoritative**; the gap is documented here,
pinned in CI, and never "fixed" by editing or dropping the constraint.

Prisma Client reads and writes the tables normally. Prisma never creates, drops or alters these objects, because this project does not use
`prisma migrate`. `db/migrate.sh` applies the SQL files and is the only schema writer.

## Gap 1: optional composite foreign keys (21 in the schema)

A composite foreign key `(tenant_id, x)` where `x` is nullable cannot be represented as a Prisma relation next to the required
`tenant` relation that shares the `tenant_id` column. `prisma migrate diff` therefore reports each one as a `DropForeignKey`.
Those 21 entries are pinned in `db/ci/prisma-diff-allowed.expected`; **any other difference fails PG-05**.
The FK stays in PostgreSQL and is enforced there (a user, merge record or survivor of another tenant is refused: tests PM-16a to PM-16j).

| Table | Constraint | Definition | Why it is optional |
|---|---|---|---|
| `audit_log` | `audit_log_tenant_id_branch_id_fkey` | `(tenant_id, branch_id) REFERENCES core.branches(tenant_id, id)` | branch is optional on an audit row |
| `departments` | `departments_tenant_id_branch_id_fkey` | `(tenant_id, branch_id) REFERENCES core.branches(tenant_id, id)` | empty for a department of the whole tenant (1C-5) |
| `departments` | `departments_tenant_id_parent_id_fkey` | `(tenant_id, parent_id) REFERENCES core.departments(tenant_id, id)` | empty for a top-level department (1C-5) |
| `employees` | `employees_tenant_id_department_id_fkey` | `(tenant_id, department_id) REFERENCES core.departments(tenant_id, id)` | an employee may have no department yet (1C-5) |
| `employees` | `employees_tenant_id_position_id_fkey` | `(tenant_id, position_id) REFERENCES core.positions(tenant_id, id)` | an employee may have no position yet (1C-5) |
| `outbox_messages` | `outbox_messages_tenant_id_branch_id_fkey` | `(tenant_id, branch_id) REFERENCES core.branches(tenant_id, id)` | branch is optional on an outbox message |
| `person_merge_operations` | `person_merge_operations_tenant_id_approved_by_fkey` | `(tenant_id, approved_by) REFERENCES core.users(tenant_id, id)` | empty until the operation is approved |
| `person_merge_operations` | `person_merge_operations_tenant_id_executed_by_fkey` | `(tenant_id, executed_by) REFERENCES core.users(tenant_id, id)` | empty until the operation is executed |
| `person_merge_operations` | `person_merge_operations_tenant_id_merge_id_fkey` | `(tenant_id, merge_id) REFERENCES core.person_merges(tenant_id, id)` | empty until the merge record exists |
| `person_merge_operations` | `person_merge_operations_tenant_id_reversed_by_fkey` | `(tenant_id, reversed_by) REFERENCES core.users(tenant_id, id)` | empty until the merge is reversed |
| `person_unmerge_operations` | `person_unmerge_operations_tenant_id_approved_by_fkey` | `(tenant_id, approved_by) REFERENCES core.users(tenant_id, id)` | empty until the unmerge is approved |
| `person_unmerge_operations` | `person_unmerge_operations_tenant_id_executed_by_fkey` | `(tenant_id, executed_by) REFERENCES core.users(tenant_id, id)` | empty until the unmerge is executed |
| `person_unmerge_operations` | `person_unmerge_operations_tenant_id_rejected_by_fkey` | `(tenant_id, rejected_by) REFERENCES core.users(tenant_id, id)` | empty unless the unmerge is rejected |
| `persons` | `persons_tenant_id_merged_into_fkey` | `(tenant_id, merged_into) REFERENCES core.persons(tenant_id, id)` | empty unless the person was merged into a survivor |
| `resources` | `resources_tenant_id_parent_id_fkey` | `(tenant_id, parent_id) REFERENCES core.resources(tenant_id, id)` | empty for a top-level resource (1C-6) |
| `role_assignments` | `role_assignments_tenant_id_decided_by_fkey` | `(tenant_id, decided_by) REFERENCES core.users(tenant_id, id)` | empty until a decision is taken |
| `role_assignments` | `role_assignments_tenant_id_revoked_by_fkey` | `(tenant_id, revoked_by) REFERENCES core.users(tenant_id, id)` | empty unless revoked |
| `sessions` | `sessions_tenant_id_device_id_fkey` | `(tenant_id, device_id) REFERENCES core.mobile_devices(tenant_id, id)` | a session may have no registered device |
| `trainer_certifications` | `trainer_certifications_tenant_id_evidence_file_id_fkey` | `(tenant_id, evidence_file_id) REFERENCES core.file_objects(tenant_id, id)` | the evidence file of a certification is optional (1C-8) |
| `trainer_certifications` | `trainer_certifications_tenant_id_verified_by_actor_fkey` | `(tenant_id, verified_by_actor) REFERENCES core.users(tenant_id, id)` | empty until the certification is verified (1C-8) |
| `trainer_profiles` | `trainer_profiles_tenant_id_photo_file_id_fkey` | `(tenant_id, photo_file_id) REFERENCES core.file_objects(tenant_id, id)` | the photo of a trainer profile is optional (1C-8) |

The four optional composite keys of `person_merge_operations` (approved_by, executed_by, merge_id, reversed_by), the three of
`person_unmerge_operations` (approved_by, executed_by, rejected_by) and `persons.merged_into` are the ones added by Phase 1C-4.
The four of `departments` (branch_id, parent_id) and `employees` (department_id, position_id) were added by Phase 1C-5 (migration 0018).
In Prisma these four columns are plain optional `String?` fields with no relation; the required relations of the same tables (tenant, person, primary branch) are modelled.

## Gap 2: partial unique indexes (14 in the schema)

A unique index with a `WHERE` clause cannot be written in `schema.prisma`, and `prisma migrate diff` does not report it in either direction.
They exist only in SQL. Prisma's `@@unique` on the same columns would be a *different, stricter* constraint and must not be added.

| Table | Index | What it enforces |
|---|---|---|
| `employee_branch_assignments` | `eba_one_live_per_branch_uq` | one ACTIVE branch assignment per employee and branch (1C-5) |
| `employees` | `employees_one_live_per_person_uq` | one live (ACTIVE or ON_LEAVE) employee record per person and tenant; a TERMINATED record does not count, so a rehire is a new record (1C-5) |
| `mfa_factors` | `mfa_one_confirmed_idx` | one confirmed factor per kind and user (rows with another state are unrestricted) |
| `person_merge_operations` | `person_merge_ops_live_source_uq` | one EXECUTED merge per source person |
| `person_merge_operations` | `person_merge_ops_open_source_uq` | one open (PROPOSED or APPROVED) merge per source person |
| `person_unmerge_operations` | `person_unmerge_ops_live_merge_uq` | one EXECUTED unmerge per merge operation |
| `person_unmerge_operations` | `person_unmerge_ops_open_merge_uq` | one open (PROPOSED or APPROVED) unmerge per merge operation |
| `persons` | `persons_tenant_phone_active_uq` | one ACTIVE person per phone number and tenant |
| `role_assignments` | `role_assignments_live_tenant_uq` | one live role assignment per user, role and tenant |
| `tenant_subscriptions` | `tenant_subscriptions_live_uq` | one live subscription per tenant |
| `trainer_profiles` | `trainer_profiles_one_live_per_employee_uq` | one profile that is not ARCHIVED per employee; an ARCHIVED profile stays as history (1C-8) |
| `trainer_specialties` | `trainer_specialties_one_active_uq` | one ACTIVE link per trainer profile and specialty; a REMOVED link stays as history (1C-8) |
| `users` | `users_tenant_email_uq` | one email per tenant among users that have one |
| `users` | `users_tenant_phone_uq` | one phone per tenant among users that have one |

## Gap 2b: exclusion constraints (1 in the schema, Phase 1C-6)

Prisma has no representation of an `EXCLUDE` constraint at all, and `prisma migrate diff` reports nothing about it. It is pinned in
`db/ci/sql-authoritative-constraints.expected` (kind `exclusion-constraint`, generated by `db/ci/sql_authoritative_objects.sql`) and in the
PG-05 inventory (kind `exclusion`).

| Table | Constraint | What it enforces |
|---|---|---|
| `resource_holds` | `resource_holds_no_overlap` | two ACTIVE holds of one resource never overlap in `[starts_at, ends_at)` (needs `btree_gist`) |

The two partial btree indexes of the same dose (`resources_parent_idx`, `resource_holds_resource_idx`) are not declared in `schema.prisma`:
declaring them made `prisma migrate diff` ask to create them (first CI run of 1C-6). They stay in the PG-05 inventory.

## Gap 3: everything else Prisma does not model

Named CHECK constraints, triggers and trigger functions, row-level security and its policies, grants, the `uuid_v7()` default function and
sequences are SQL-only. They are listed object by object in `db/ci/unmodelled-objects.expected` (pinned, sorted with `LC_ALL=C`) and each one
maps to named tests in `db/ci/unmodelled-coverage.map` (PG-05 criterion 4 and 4b).

## How a future change cannot silently drop one of these

| Guard | Where | What it catches |
|---|---|---|
| Prisma diff pin | `db/ci/pg05_checks.sh` step PG05-3, `db/ci/prisma-diff-allowed.expected` | any new, missing or changed foreign-key difference between the migrated database and `schema.prisma` |
| Inventory pin | PG05-4, `db/ci/unmodelled-objects.expected` | any added or removed index, CHECK, trigger, policy, grant or function |
| SQL-authoritative pin | `db/ci/person_review_checks.sh` PR-1, `db/ci/sql-authoritative-constraints.expected` (generated by `db/ci/sql_authoritative_objects.sql`) | any optional composite FK or partial unique index that is dropped, renamed or redefined, a pin that no longer equals the Prisma diff pin, an object missing from this document |
| Negative proofs | `person_review_checks.sh` PR-4 | demonstrates that dropping an index, dropping a foreign key, or adding an unreviewed column makes the checks fail |
| Behavioural tests | `db/tests/49_person_merge.sql` PM-16, PM-11s, PM-12q | the constraints still refuse what they must (cross-tenant FK, second EXECUTED merge, second EXECUTED unmerge, open-unmerge conflict, duplicate ACTIVE phone) |

To change one of these objects, change the migration (a new numbered file), regenerate the pins with their generator queries, update this
document, and review the diff of the pinned files. A pull request that edits a pin without a migration, or a migration without the pin, fails CI.

## Limits (stated, not hidden)

* `person_review_checks.sh` and the Prisma pins prove the objects exist and have the pinned definitions; the *behavioural* proof is the SQL test suite.
* Prisma validation succeeding is never evidence that these constraints exist. Only the pinned lists and the tests are.
* Every pin was generated from a freshly migrated database. The numbers of the last CI run are recorded in the Phase 1C-4 remediation section of `docs/phase-1b/ACCEPTANCE-GATE.md`.
