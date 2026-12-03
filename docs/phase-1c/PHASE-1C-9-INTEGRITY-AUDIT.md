# Phase 1C-9: Integrity Audit and Closure Package

> **AUTHOR-EXECUTED AUDIT EVIDENCE — NOT AN INDEPENDENT REVIEW.** Every check below was run by the same agent that built Phase 1C. No independent reviewer has looked at this package. Section 13 (INDEPENDENT REVIEW SIGN-OFF) and section 14 (OWNER FINAL PHASE 1C CLOSURE SIGNATURE) are **uncompleted on purpose**.
> **Documentation and audit evidence only.** Authorised by the owner's message of 2026-12-03 05:46 ("OWNER RULINGS (Q1-Q8) & FORMAL EXECUTION AUTHORIZATION - PHASE 1C-9 - INTEGRITY AUDIT & CLOSURE PACKAGE ONLY"). No migration (`0024` or any other), no change to `0001`-`0023`, no change to `prisma/schema.prisma`, tests, CI workflows or application code was made. No technical defect was repaired, suppressed or reclassified (ruling Q2).
> **Nothing in this package closes Phase 1C, accepts a dose that the owner has not accepted, or approves production.** Closure is the owner's act (section 14).

## 1. Authorisation and scope

| Ruling | What it fixed | How this package applies it |
|---|---|---|
| Q1 | Audit migrations `0006`-`0023`, checking cross-dose dependencies against `0001`-`0005`; all twelve checks, including 1C-1 and 1C-3 | Checks 1-12 run over `0001`-`0023` applied in order to a fresh database; migration ordering and FK edges checked across all 23 files (check 11) |
| Q2 | Report-only for technical defects; for each finding: exact finding, affected object, reproducible evidence, impact and severity, whether it blocks development handoff / production activation / neither, a recommended separate remediation phase or owner decision | Section 6 |
| Q3 | Run all twelve checks on the repository, a fresh scratch database, the catalog, source files and docs; label the evidence; leave a visibly uncompleted independent-review sign-off | Sections 2-5, 13 |
| Q4 | Audit 1C-1 and 1C-3; verify run, SHA, workflow result and the 1,702 count; add formal acceptance rows only if no material defect and the evidence supports it; do not infer acceptance from later dependence | Section 8; rows in `docs/phase-1b/ACCEPTANCE-GATE.md` |
| Q5 | Reconcile `docs/ops/DEFERRED-FEATURES-REGISTER.md`; keep "decision resolved" distinct from "whole 1C-6 accepted" | Section 9; register updated |
| Q6 | Development handoff, not production approval; handoff matrix | Section 12.2 |
| Q7 | Documentation + audit evidence only; no new CI, tests, workflow or migration changes | Scripts live in `/tmp` of the authoring workspace and are reproduced in Appendix A; nothing was added to `db/` or `.github/` |
| Q8 | RO-3d stays LEAVE AND WATCH in `docs/ops/OPEN-RISK-REGISTER.md` with five stated fields | Section 6 (F9-01) and the register |

## 2. Audit identity, environment and method

| Item | Value |
|---|---|
| Commit audited | `41464e1ad2066385f8370d73d4cb4f71e83e40bb` (`HEAD` and `origin/main` at the start of the audit; message "docs: record 1C-8 formal sign-off and deliver the Phase 1C-9 pre-execution plan (documentation only)") |
| Audit date | 2026-12-03 (Africa/Cairo), after the owner's 05:46 message |
| Database | **LOCAL ONLY.** Scratch PostgreSQL 16.15 cluster (`/tmp/pg5433`, socket `/tmp`, port 5433, user `postgres`), fresh database `a9_audit`, migrations `0001`-`0023` applied in order with a plain `psql -v ON_ERROR_STOP=1 -f` loop (all 23 `APPLIED`, none failed; `a9_db.sh`). `db/migrate.sh` was **not** used locally; its idempotency and pooled-run behaviour are quoted from CI (check 11). |
| Roles seen in the catalog | `app_migrator`, `app_relay`, `app_reporting`, `app_runtime`, `platform_admin` (migration `0001`) |
| CI facts | Read from GitHub with `gh run list` / `gh run view` / `gh run view --log` for every run named in section 5. This is the only way the author can observe CI; the author cannot start an independent run. |
| Not available locally | Prisma CLI (so `prisma validate`, `prisma migrate diff` and PG05-3 are **CI-only**), PgBouncer (so pooled runs are **CI-only**) |
| Evidence classes used | **VERIFIED** = read from the catalog, a file, or GitHub in this audit; **AUTHOR ASSERTION** = the author's reading or classification, which the owner may reject; **UNRESOLVED** = not established |
| Repository effect | None from the audit itself: all scripts and outputs are under `/tmp`; `.claude/.skipper-session` is tracked and shows as modified (changed by a plugin hook, not by this work); it was not touched by the audit and is not staged in the delivery commit |

Exact SQL and shell for every check is in **Appendix A**; the raw outputs (long lines cut to 200 characters) are in **Appendix B**.

## 3. Result summary

Result words: **PASS** = the property held for everything inspected; **CONDITIONAL** = it held where inspected but a gap, a limit or an unresolved comparison remains (named); **FAIL** = a defect was demonstrated. No check was a FAIL. Nothing here is a verdict on production readiness.

| # | Check | Result | One-line basis |
|---|---|---|---|
| 1 | Tenant isolation (RLS) | **PASS** | 41 of 41 tables with `tenant_id`: ENABLE + FORCE + identical `tenant_isolation` policy for `app_runtime`; 9 tables without `tenant_id` listed and explained |
| 2 | Tenant-consistent keys | **PASS** | 60 of 60 foreign keys between tenant tables are composite with `tenant_id`; 0 single-column |
| 3 | No-delete / append-only | **CONDITIONAL** | 17 tables block DELETE by trigger, 25 only by the absence of a grant; doc match partial; 7 of the 25 have no literal DELETE test |
| 4 | Grants | **CONDITIONAL** | `app_runtime` has whole-table UPDATE on 8 tables (5 documented in `0006`); column-level UPDATE on 18 tables / 85 columns; no TRUNCATE, REFERENCES or TRIGGER anywhere |
| 5 | SECURITY DEFINER inventory | **PASS** | exactly 6, all in `core`, owner `app_migrator`, `search_path = pg_catalog, pg_temp`, no PUBLIC EXECUTE, no dynamic SQL |
| 6 | Trusted actor (F-5) coverage | **CONDITIONAL** | 9 of 34 writable tables require a verified actor, 5 record it when present, 20 have no actor trigger; consistent with the documented F-5 scope, which leaves the application half open |
| 7 | Audit coverage and personal text | **CONDITIONAL** | 13 of 41 tenant tables have audit triggers; `app_runtime` can insert a non-`security.*` audit row with a free `actor_id` (probe succeeded); no personal values found in audit details |
| 8 | Permission catalogue | **PASS** | 13 codes in the database; every code literal referenced in function bodies exists; heuristic scan |
| 9 | Prisma / SQL mirror and the 27 UNCOVERED objects | **CONDITIONAL** | PG05-4, PG05-4b, PR-1, PR-2 reproduced locally and equal to the pins; PG05-3 is CI-only; 27 objects classified (14 NEEDS-TEST, 13 ACCEPTED-RISK proposed) |
| 10 | Test inventory | **CONDITIONAL** | 25 files, sum of per-file counts = 1,702 = CI; 303 required ids; but CI of the audited commit FAILED at RO-3d (finding F9-01) |
| 11 | Migration mechanism | **PASS** | 23 files, numbers 0001-0023 with no gap; 109 FK edges, 0 ordering violations; idempotent re-run and pooled-run acceptance are CI-quoted, not re-run |
| 12 | Concurrency tests | **PASS** | tests 52, 55, 58, 60 state a direct connection in their own headers; 50 and 51 take the pooled port; no pooled claim is made for 52/55/58/60 |

## 4. The twelve checks

Each check lists what it proves and what it does not.

### Check 1. Tenant isolation

- **Method:** `chk_1_5.sql` sections 1a-1d, `extras.sh` E1 (Appendix A).
- **Evidence (VERIFIED, catalog):** 50 tables in `core`; 41 carry `tenant_id` and all 41 have ENABLE and FORCE row level security and a `tenant_isolation` policy (`tid_missing_something = 0`). The policy expression is identical on all 41: `USING (tenant_id = core.current_tenant_id())` and the same `WITH CHECK`, command ALL, role `app_runtime`. Nine tables have no `tenant_id`: eight catalogue or platform tables with RLS off (`actor_assertion_keys`, `domain_event_registry`, `permissions`, `person_relationship_registry`, `plan_entitlements`, `plan_permissions`, `plans`, `platform_counters`) and `tenants` (RLS forced; `tenant_isolation` for reads plus `platform_admin_all`). No `app_runtime` INSERT or UPDATE grant exists on the eight RLS-less tables (check 6b).
- **Proves:** at catalog level, the isolation mechanism is uniform across every tenant table at migration `0023`.
- **Does not prove:** that each policy behaves correctly at run time (that is the job of `10_isolation.sql`, 22 assertions, read from CI), that no tenant data sits in the eight RLS-less tables (judged only by the absence of a `tenant_id` column), or behaviour under pooled connections (CI only).

### Check 2. Tenant-consistent keys

- **Method:** `chk_1_5.sql` sections 2a-2c.
- **Evidence (VERIFIED):** 60 foreign keys between tenant tables; 60 are composite and include `tenant_id`; 0 are not. 46 further keys run from a tenant table to a non-tenant table (the `tenants` root, `permissions`, `plans`, `person_relationship_registry`).
- **Proves:** no single-column foreign key crosses two tenant tables.
- **Does not prove:** semantics of optional composite keys (PR-1 pins 21 of them and CI reports `fk=21`), or that application code never writes a wrong `tenant_id` (RLS `WITH CHECK` is the second layer).

### Check 3. No-delete and append-only

- **Method:** `chk_1_5.sql` sections 3a-3b; `g14.sh`-`g16.sh` (doc and test match).
- **Evidence (VERIFIED):** of 50 tables, `app_runtime` can DELETE on 2 (`role_permissions`, `idempotency_keys`), `platform_admin` on 7; no role has TRUNCATE; 17 tables block DELETE with a `core.forbid_mutation` trigger; **25 tables are protected only by the absence of any DELETE grant** (`actor_assertion_keys`, `actor_assertion_uses`, `branches`, `domain_event_registry`, `inbox_messages`, `mfa_factors`, `mobile_devices`, `outbox_messages`, `permissions`, `person_merge_relationships`, `person_relationship_registry`, `persons`, `plans`, `platform_counters`, `refresh_tokens`, `role_assignment_branches`, `role_assignment_departments`, `role_assignments`, `roles`, `sequence_counters`, `sessions`, `tenant_subscriptions`, `tenants`, `user_credentials`, `users`).
- **Doc match (VERIFIED where quoted):** `0006` states "nothing to PUBLIC, no DELETE"; `TRAINER-CORE.md` line 12 says "no delete"; `PERSON-RELATIONSHIP-REGISTRY.md` lines 112 and 116 list DELETE and TRUNCATE denial. **UNRESOLVED:** `EMPLOYEE-CORE.md` and `RESOURCE-CORE.md` contain no explicit delete statement that a keyword search found, so the doc comparison was not completed for 1C-5 and 1C-6; the DELETE grants on `role_permissions` and `idempotency_keys` were not matched to a doc line.
- **Test match (VERIFIED by literal search):** 7 of the 25 tables (`actor_assertion_keys`, `actor_assertion_uses`, `domain_event_registry`, `inbox_messages`, `outbox_messages`, `sequence_counters`, `tenants`) have no `DELETE FROM core.<table>` in `db/tests`. A DELETE refusal may be tested through a generic test; that was not established.
- **Result:** CONDITIONAL (finding F9-06).
- **Proves:** which tables can lose rows through each role, today.
- **Does not prove:** that a future grant cannot be added without a test failing for the 25.

### Check 4. Grants

- **Method:** `chk_1_5.sql` sections 4a-4f, `chk_4g.sql`, `chk_6_8.sql` section 4i-4j.
- **Evidence (VERIFIED):**

| Role | SELECT | INSERT | UPDATE whole table | DELETE | TRUNCATE / REFERENCES / TRIGGER |
|---|---|---|---|---|---|
| `app_runtime` | 43 tables | 34 | 8 | 2 | 0 |
| `platform_admin` | 26 | 14 | 8 | 7 | 0 |
| `app_relay` | 2 | 0 | 0 | 0 | 0 |
| `app_reporting` | 0 | 0 | 0 | 0 | 0 |

  `app_runtime` column-level UPDATE: 18 tables, 85 columns. Whole-table UPDATE for `app_runtime`: `branches`, `idempotency_keys`, `mfa_factors`, `mobile_devices`, `sequence_counters`, `sessions`, `user_credentials`, `users`. Five of them (`users`, `user_credentials`, `mobile_devices`, `sessions`, `mfa_factors`) are granted in `0006_core_identity.sql` line 159 under the heading "nothing to PUBLIC, no DELETE". Sixteen `core` functions are executable by PUBLIC, all SECURITY INVOKER helpers or trigger functions (4g).
- **Result:** CONDITIONAL. The 1C-1 whole-table grants are intentional and visible in the migration; the match of `branches`, `idempotency_keys` and `sequence_counters` to a documented design was not completed. Findings F9-03 and F9-07.
- **Proves:** the exact privilege matrix at `0023`.
- **Does not prove:** that column lists are minimal for their purpose (the gate says column grants are tested by behaviour only, line 212).

### Check 5. SECURITY DEFINER inventory

- **Method:** `chk_1_5.sql` section 5; `extras.sh` E2.
- **Evidence (VERIFIED):** exactly six functions: `assume_actor`, `current_actor_id`, `person_operation_audit`, `record_actor_assertion_event`, `verified_actor`, `verify_actor_assertion`. All owned by `app_migrator`, all `search_path = pg_catalog, pg_temp`, none executable by PUBLIC; `app_runtime` can execute only `assume_actor` and `current_actor_id`; none of the six bodies uses dynamic `EXECUTE`; none exists outside `core`; none lacks a pinned `search_path`. This equals the S05 pin of six.
- **Proves:** the definer surface is exactly the documented one.
- **Does not prove:** that each definer body is free of logic defects (not a code review).

### Check 6. Trusted actor (F-5) coverage

- **Method:** `chk_6_8.sql` sections 6a-6b; docs `EMPLOYEE-CORE.md` line 24, `RESOURCE-CORE.md` lines 15 and 22, `TRAINER-CORE.md` line 30.
- **Evidence (VERIFIED):** of the 34 tables on which `app_runtime` holds INSERT or UPDATE:
  - **9 require a verified actor** through a guard: `person_merge_operations`, `person_merge_relationships`, `person_unmerge_operations` (the 1C-4 guard, `core.current_actor_id`) and `resources`, `resource_holds`, `specialties`, `trainer_profiles`, `trainer_specialties`, `trainer_certifications` (`core.resource_require_actor`, which raises unless a verified actor exists or the user is `app_migrator`).
  - **5 record the actor if one exists, otherwise SYSTEM**: `departments`, `positions`, `employees`, `employee_branch_assignments`, `file_objects`. `EMPLOYEE-CORE.md` line 24 describes exactly this behaviour, so it is as documented.
  - **20 have no actor-related trigger**: `audit_log`, `branches`, `consent_records`, `idempotency_keys`, `inbox_messages`, `mfa_factors`, `mobile_devices`, `outbox_messages`, `person_merges`, `persons`, `refresh_tokens`, `role_assignment_branches`, `role_assignment_departments`, `role_assignments`, `role_permissions`, `roles`, `sequence_counters`, `sessions`, `user_credentials`, `users`.
- **AUTHOR ASSERTION:** the classification of "require" versus "record" rests on the function names in the 6a list and on the dose documents, not on a line-by-line reading of every guard body.
- **Result:** CONDITIONAL. It matches the documented F-5 position (database half delivered, Actor Issuer and application half not built), so it is a standing exposure, not a new defect (finding F9-05).
- **Proves:** which write paths the database can tie to a verified actor today.
- **Does not prove:** that any production caller can obtain a verified actor (the issuer does not exist; the tests use the test-key path of `00_setup.sql`).

### Check 7. Audit coverage and personal text

- **Method:** `chk_6_8.sql` sections 7a-7g, `chk7b.sql`, `chk7c.sql`, `chk7d.sql`; function-body reading of `person_unmerge_execute`.
- **Evidence (VERIFIED):** 13 of 41 tenant tables have an audit trigger (`departments`, `employee_branch_assignments`, `employees`, `file_objects`, `person_merge_operations`, `person_unmerge_operations`, `positions`, `resource_holds`, `resources`, `specialties`, `trainer_certifications`, `trainer_profiles`, `trainer_specialties`). `audit_log` allows INSERT and SELECT to `app_runtime` and `platform_admin` and no UPDATE or DELETE to anyone; its policies are `tenant_isolation` (`app_runtime`), `definer_insert` (`app_migrator`) and `platform_admin_all`. **Probe (7d, rolled back, scratch only):** as `app_runtime`, an INSERT into `core.audit_log` with a free `actor_id` **succeeded**. This is the documented AA-07i behaviour: only `security.*` actions are definer-only. The first probe script (`chk7c.sql`) failed on a wrong column name (`tenants.name`) and is superseded by `chk7d.sql`.
- **Personal text:** a keyword scan of the 12 audit-writing function bodies flagged `phone` in `person_unmerge_execute`. Reading the body: the word occurs in a blocker sentence ("another ACTIVE person now holds the phone number of the source person"); the audit `details` carry that sentence, not a phone value. No personal value was found in any audit `details` object. The scan is a keyword heuristic and is not exhaustive.
- **Result:** CONDITIONAL (findings F9-04).
- **Proves:** which tables are audited by trigger, and that runtime cannot rewrite or delete audit rows.
- **Does not prove:** that every identity and authorisation mutation is audited (28 tenant tables have no audit trigger; the gate states role-change audit rows are the application's duty, line 210).

### Check 8. Permission catalogue

- **Method:** `chk_6_8.sql` section 8; `g11.sh` (codes referenced in tests and migrations).
- **Evidence (VERIFIED):** 13 codes: `audit.read`, `branch.manage`, `branch.read`, `person.merge`, `resource.hold.release`, `role.approve_sensitive`, `role.assign`, `role.assign_sensitive`, `role.manage`, `role.read`, `user.invite`, `user.manage`, `user.read`. Every permission literal in a function body (`audit.read`, `branch.read`, `person.merge`, `role.approve_sensitive`, `role.assign`, `role.assign_sensitive`, `role.read`, `user.invite`, `user.read`) exists in the catalogue. Dotted strings in tests and migrations that are not catalogue codes are audit action names (`person.merged`, `resource.create` and similar) and test labels (`invoice.main`), not permissions. A fresh database seeds no `role_permissions` or `plan_permissions` rows.
- **Result:** PASS, as a pattern-based scan. `resource.hold.release` is in the catalogue and no system role holds it (RC-01h); no function-body literal for it was found by the scan, so the release check itself was not read in this audit (RC-04 tests it in CI).
- **Does not prove:** that every code is checked where the docs say it is.

### Check 9. Prisma / SQL mirror and the 27 UNCOVERED objects

- **Method:** `chk9.sh` (local reproduction of PG05-4, PG05-4b, PR-1, PR-2); PG05-3 quoted from CI run `47011691499`.
- **Evidence:**
  - **LOCAL, VERIFIED:** PG05-4 inventory 679 lines, equal to the pinned list; PG05-4b objects=679, covered by a named test=652, uncovered=27, problems=0; PR-1 live SQL-authoritative objects equal the 36 pinned (21 optional composite FKs, 14 partial unique indexes, 1 exclusion constraint); PR-2 14 candidates, 0 unregistered, 0 stale. These equal the CI figures.
  - **CI-ONLY, QUOTED:** PG05-3 "the only differences are the pinned, deliberately unmodelled ones" (needs the Prisma CLI). Run `47011691499`, job `db`.
- **27 UNCOVERED objects:** classified in section 7.
- **Result:** CONDITIONAL. The three pins agree where the author could run them; the Prisma diff was not reproduced.
- **Does not prove:** that Prisma models and SQL agree on behaviour, only on the pinned inventory.

### Check 10. Test inventory

- **Method:** `chk10.sh` reads the `TEST-FILE` lines of the first suite run in CI run `47011691499` and the header of each test file.
- **Evidence (VERIFIED from the GitHub log):** 25 distinct test files, sum of `pass` = 1,702, `fail` = 0, read from the first (direct) suite run; `RESULT: 1702 assertions passed, 0 failed` is printed in each of the three suite runs (`ci_doses.sh` output); `REQUIRED-IDS checked=303 missing=0` (`db/ci/required-test-ids.expected` holds 303 ids).

| Test file | Assertions | Group (author's mapping) |
|---|---|---|
| `10_isolation.sql` | 22 | base (0001-0005) |
| `20_roles_privileges.sql` | 17 | base |
| `30_kernel.sql` | 29 | base |
| `40_structure.sql` | 8 | base |
| `45_check_constraints.sql` | 26 | base |
| `46_platform_admin_and_remaining.sql` | 19 | base |
| `50_sequence_concurrency.sh` | 3 | base |
| `47_identity.sql` | 80 | 1C-1 |
| `48_authorization.sql` | 144 | 1C-2 |
| `49_authorization_amendment.sql` | 8 | 1C-2 (0008) |
| `49_authorization_three_person.sql` | 13 | 1C-2 (0010) |
| `49_platform_subscription.sql` | 118 | 1C-3 |
| `49_person_consent.sql` | 95 | 1C-4 |
| `49_person_merge.sql` | 261 | 1C-4 |
| `51_person_merge_concurrency.sh` | 22 | 1C-4 |
| `52_registry_runtime_privileges.sh` | 23 | 1C-4 |
| `53_actor_assertion.sql` | 109 | F-5 (0017) |
| `54_employee_core.sql` | 199 | 1C-5 |
| `55_scope_lock_concurrency.sh` | 111 | 1C-5b |
| `56_file_objects.sql` | 66 | 1C-7 |
| `57_resource_core.sql` | 97 | 1C-6 |
| `58_resource_overlap_concurrency.sh` | 90 | 1C-6 |
| `59_trainer_core.sql` | 103 | 1C-8 |
| `60_trainer_concurrency.sh` | 39 | 1C-8 |
| `00_setup.sql` | 0 | fixtures |

  The base files sum to 124; the gate recorded 123 at the end of 1B and 203 = 123 + 80 for 1C-1. The one-assertion difference was not investigated (section 10, U-4).
- **Result:** CONDITIONAL, because the commit audited is not CI-green (F9-01). The inventory itself is consistent.
- **Does not prove:** that each assertion is strong. Successful CI logs print per-file counts, not individual PASS lines.

### Check 11. Migration mechanism

- **Method:** `chk10_12.sh` (file list, numbering, FK edge order).
- **Evidence (VERIFIED locally):** 23 files, last number 23, 0 gaps. 109 foreign-key edges between tables checked against the migration that creates each table: 0 violations, 0 unmapped; 75 of them cross migrations (referenced table created earlier). Migration `0021` (1C-7) is numbered before `0022` (1C-6), so migration numbers are not dose order.
- **CI-QUOTED (run `47011691499`):** `PG05-1: files=23 applied=23 rerun_skipped=23 rc=0/0` (idempotent re-run); `PG05-2: pooled run ACCEPTED, resulting schema identical-to-direct (not refused; policy is to run migrations over DIRECT_URL only)`. Not re-run locally: idempotency is not claimed from this audit.
- **Result:** PASS for ordering and numbering; idempotency and pooled behaviour are CI-quoted.

### Check 12. Concurrency tests

- **Method:** `chk10_12.sh` reads each test header and `db/run_tests.sh`.
- **Evidence (VERIFIED):** the headers of `52`, `55`, `58` and `60` each state that every session connects **direct** to PostgreSQL (`ADMIN_PORT`), never through PgBouncer; `58` and `60` add "these three runs (direct, pool-1, pool-2) add NO pooled evidence". `50` and `51` have no such statement and `run_tests.sh` starts them on `PGPORT` (the pooled port in the pooled CI steps), so they do run pooled. The assertion counts are in check 10.
- **Result:** PASS: no pooled claim is made for `52`, `55`, `58`, `60`. Finding F9-09 records the consequence.

## 5. CI evidence (read from GitHub; the author's own runs, not independent)

Workflow `db-ci`, repository `amer7422-code/arimasgym-platform`. Every run URL has the form `https://github.com/amer7422-code/arimasgym-platform/actions/runs/<run id>`. "Assertions" is the `RESULT` line of the SQL suite (the same number in direct, pool 1 and pool 2).

| Dose or item | Run id | Commit SHA | Result | Assertions |
|---|---|---|---|---|
| 1C-1 (`0006`) | 46534592585 | `21d060abd2ff6579206d6acae3a443177a415f89` | success, 23/23 steps | 203 |
| 1C-2 (`0007`) | 46550505177 | `16bb148481c85c98bc20b9293d6e4d321cffe415` | success, 23/23 | 347 |
| 1C-3 (`0009`, with `0008`) | 46555162702 | `9a38d38329468e6b02ddb01bc6821e7dba2c2d2d` | success, 23/23 | 473 |
| 1C-4 (`0010`, `0011`) | 46558287893 | `c814b0ff18c657d2005cbcf42b84dae6d8f0c096` | success, 23/23 | 573 |
| 1C-4 gap work (`0012`-`0014`) | 46575387894 | `6570543` (short SHA as listed by `gh`) | success | not extracted in this audit |
| 1C-4 remediation (`0015`, `0016`) | 46689072578 | `641f43a68ff5dcdcdc9cabd5c9a507dade21a64c` | success, 24/24 | 884 |
| F-5 (`0017`) | 46770742320 | `b6e4e3614f60fec2234a114e6894557564d48f43` | success, 25/25 | 997 |
| 1C-5 (`0018`, `0019`) | 46781471828 | `081123990e32d244655244211034ab5fa3c31ae6` | success, 25/25 | 1,167 |
| 1C-5b (`0020`) | 46913516117 | `3fb86bb9a3314852032ac5cb620dd20dd76fda85` | success, 25/25 | 1,307 |
| 1C-7 (`0021`) | 46951553919 | `58c25cc680a3766fad48b4fd252dd6091a34d808` | success, 25/25 | 1,373 |
| 1C-6 (`0022`) first push | 46994782946 | `0a85ac06d9a72feeb93a6228e3c99e1b3bbd0707` | **failure** (PG-05 Prisma diff differed from the pin; fixed in the next commit) | not applicable |
| 1C-6 second push | 46995954604 | `f74ca8b976c9fc15928c0f94524f8460693bbd2d` | success | 1,530 (per the gate row; log not re-read for the count in this audit) |
| 1C-6 | 46997101333 | `860633685e02ad1483f57dced5beeede60e63ffc` | success, 25/25 | 1,530 |
| 1C-6 closure patch, attempt 1 | 47003370241 | `6359728597dddce50ea1c547afb0691e6243b898` | **failure** at RO-3d, step "SQL suite THROUGH PgBouncer, server pool size 1" | not applicable |
| 1C-6 closure patch, attempt 2 | 47003370241 | same | success, 25/25 | 1,560 (`REQUIRED-IDS checked=161 missing=0`) |
| 1C-6 closure docs | 47006543417 | `347365d3a63735071f59a238813cb2243eea4b9f` | success | not extracted |
| 1C-6 sign-off docs | 47008699040 | `1af1c4e` | success | not extracted |
| 1C-8 (`0023`) | 47011691499 | `b8154ecd8af1da146b0d9dbe83e7e998f4c089cb` | success, attempt 1, 25/25 | **1,702**, `REQUIRED-IDS checked=303 missing=0` |
| 1C-8 CI-evidence docs | 47012752200 | `82bcd17a96e09e1e2407561423e39c2c2a5cbfd3` | success, attempt 1, 25/25 | **1,702**, 303 ids |
| **Commit audited** (1C-9 plan, docs only) | **47015767001** | **`41464e1ad2066385f8370d73d4cb4f71e83e40bb`** | **FAILURE**, attempt 1, 10 of 25 steps ok; failed step "SQL suite, direct connection" at RO-3d | not applicable |

- **The reported 1,702 is verified** (ruling Q4): runs `47011691499` and `47012752200` are `completed / success`, `RESULT: 1702 assertions passed, 0 failed`, and the per-file `TEST-FILE` lines sum to 1,702 (check 10).
- **The audited commit is not CI-green.** Run `47015767001` failed on a docs-only commit; see F9-01.
- **Post-delivery CI observation (added after the first push of this package):** the commit that delivered this package, `8c2fb0f93709e164baef2887255ea5bde63ebfef` (documentation only), ran as `db-ci` run `47033783392`, https://github.com/amer7422-code/arimasgym-platform/actions/runs/47033783392, attempt 1: job `db` **FAILURE**, step "SQL suite THROUGH PgBouncer, server pool size 1", assertion RO-3d (RO-3a, RO-3b, RO-3c passed). The preceding direct step passed: `RESULT: 1702 assertions passed, 0 failed`. Not re-run, no test or workflow changed. This is the **third** RO-3d failure and the second on a docs-only commit; the "10 attempts, 9 runs" count in the next bullet was written before it, and the count is now **3 failures in 11 attempts**.
- **RO-3d history, all attempts that included test 58 (10 attempts, 9 runs):** two failed at RO-3d (`47003370241` attempt 1, pool-1 step; `47015767001`, direct step); eight did not (the 1C-6 first run `46994782946` failed elsewhere, after the SQL suites passed). In both failures `RO-3a`, `RO-3b` and `RO-3c` ("exactly ONE of the six committed") **passed** and only `RO-3d` ("the other five were refused by the exclusion constraint") failed. Cause not established; not reproduced in 12 local repeats (earlier log entry).
- **Limits of every row above:** author's own run; READ COMMITTED assumed; verified actor is the test-key path; pooled steps do not run the direct-only tests 52, 55, 58, 60 through the pooler.

## 6. Findings (report-only; nothing was repaired)

**Severity scale (author's rating; the owner may re-rate):** HIGH = an isolation or integrity breach was demonstrated; MEDIUM = a control gap or a reliability problem with real exposure, mitigated or unproven; LOW = hardening or an observation. **No HIGH finding was made.** "Blocks" columns state the author's reading: *dev* = development handoff (Q6), *prod* = production activation.

| ID | Finding | Affected | Reproducible evidence | Impact and severity | Blocks dev / prod | Recommended separate phase or owner decision |
|---|---|---|---|---|---|---|
| **F9-01** | **RO-3d failed again, on a docs-only commit; the audited commit is not CI-green.** The owner's ruling (03:05) was "leave and watch ... unless it recurs"; the recurrence condition appears met. In both failures the single-winner property held (RO-3c passed) and only the assertion that all five losers were refused by the exclusion constraint failed. `60_trainer_concurrency.sh` line 14 records "the RO-3d lesson of 1C-6": never count one specific error text across racing sessions. | `db/tests/58_resource_overlap_concurrency.sh` (1C-6), migration `0022` exclusion constraint | CI runs `47003370241` (attempt 1) and `47015767001`, log lines "TEST FAILED: RO-3d the other five were refused by the exclusion constraint"; `gh run view 47015767001` | **MEDIUM.** CI cannot be read as green until the cause is known; the integrity property (one winner) held in both. **AUTHOR HYPOTHESIS, unverified:** the assertion counts a refusal reason across six racing sessions, as the 1C-8 header suggests. | dev: **neither, in the author's reading, but the owner must rule before signing** (trigger met) / prod: Resource Core activation should wait until the cause is established or the assertion risk is accepted | Owner decision: keep LEAVE AND WATCH with the recurrence recorded, or authorise a separate test-hardening phase (a change to a test, which 1C-9 may not make). The docs commit of this package will add one more CI observation. |
| **F9-02** | **No independent review of any Phase 1C dose is evidenced.** Acceptance of 1C-4 to 1C-8 rests on the author's own CI runs and the author's own self-review; the gate says so for 1C-5b, 1C-6 and 1C-7. | 1C-1 to 1C-8 | gate rows of 2026-12-02 19:50, 2026-12-02 23:56, 2026-12-03 02:17 and 03:05 | **MEDIUM (process).** Limits how far any status can be relied on. | dev: neither (Q6 allows development handoff) / prod: **yes** (Q6: independent review required for the production blockers) | Owner decision: who performs the independent review and on what scope; section 13 is the form. |
| **F9-03** | **`app_runtime` has whole-table UPDATE on 8 tables** (`branches`, `idempotency_keys`, `mfa_factors`, `mobile_devices`, `sequence_counters`, `sessions`, `user_credentials`, `users`). Five are deliberate in `0006`; later doses use column lists. | `0006` and earlier migrations | `chk_1_5.sql` 4a-4b; `0006` line 159 | **LOW-MEDIUM.** RLS confines every UPDATE to the caller's tenant and 6 of the 8 have `forbid_tenant_change`; but any column (for example a credential hash column on `user_credentials`) is writable by the runtime role. | neither / prod: review before production | A hardening dose to narrow to column lists, or an owner decision to accept as designed. |
| **F9-04** | **Audit coverage is partial and the runtime can write non-`security.*` audit rows with a free `actor_id`.** Only 13 of 41 tenant tables have audit triggers; identity, authorisation, person and consent writes rely on application-written audit. | `core.audit_log`; 28 un-triggered tenant tables | 7d probe "INSERT with a free actor_id SUCCEEDED" (documented as AA-07i); 7g list | **MEDIUM.** Not new: it is the documented F-5 application half. | neither / **prod: yes**, with F-5 | Close with the Actor Issuer and an application-audit design, then independent review. |
| **F9-05** | **Actor-guard coverage is limited to 14 of 34 writable tables** (9 required, 5 optional); 20 tables have no actor trigger. | identity, authorisation, person, consent, kernel tables | check 6a-6b output | **MEDIUM.** As documented in the F-5 scope; the Actor Issuer does not exist, so production identity cannot be established. | neither / **prod: yes** (F-5 application half) | Phase that builds the Actor Issuer and decides which of the 20 need a required actor. |
| **F9-06** | **25 tables are protected from DELETE only by the absence of a grant**; 7 of them have no literal DELETE test; doc match not completed for 1C-5 and 1C-6. | list in check 3 | 3a-3b; `g14.sh`-`g16.sh` | **LOW.** A later grant would not be caught by the table's own test. | neither / neither | Optional test-additions dose (needs authorisation: tests are frozen in 1C-9). |
| **F9-07** | **`idempotency_keys` and `sequence_counters` have whole-table UPDATE and no `forbid_tenant_change` trigger**; seven other tenant tables lack the trigger too (`actor_assertion_events`, `actor_assertion_uses`, `audit_log`, `consent_records`, `inbox_messages`, `person_merges`, `person_merge_relationships`); six are insert-only, append-only or not writable by the runtime, and `person_merge_relationships` has a guarded UPDATE. | `0003`/`0004` objects | 4i-4j | **LOW.** RLS `WITH CHECK` already stops a row moving to another tenant. | neither / neither | Fold into the F9-03 hardening dose or accept. |
| **F9-08** | **27 objects are UNCOVERED by a named test** (14 NEEDS-TEST, 13 ACCEPTED-RISK as proposed in section 7). | trainer, resource tables; `outbox_pending_idx` | `chk9.sh` | **LOW.** Mostly instances of shared triggers and constraints whose behaviour other tests exercise. | neither / neither | Optional test-additions dose. |
| **F9-09** | **Concurrency tests 52, 55, 58 and 60 run only on a direct connection.** The pooled CI steps repeat them but add no pooled evidence. | tests 52, 55, 58, 60 | test headers; `run_tests.sh` | **LOW (documented).** No pooled claim exists for lock-wait behaviour. | neither / prod: R-02 relevance remains | Covered by R-02 and PG-07 closure. |
| **F9-10** | **Base-suite count is 124 now; the gate records 123 at the end of 1B** (203 = 123 + 80). | base test files | check 10 table | **INFO.** Likely a later change to a base file; not investigated. | neither / neither | Optional reconciliation by the author in a future dose. |

**Not found as defects:** RLS and FORCE coverage, FK composition, SECURITY DEFINER inventory, migration ordering, permission catalogue (checks 1, 2, 5, 11, 8).

## 7. The 27 UNCOVERED objects (PG05-4b)

Classification is the **author's proposal**; "ACCEPTED-RISK" is not an owner acceptance. NEEDS-TEST means "a named test would raise coverage"; nothing was added.

| Group | Objects | Class | Basis |
|---|---|---|---|
| 12 triggers: `touch` and `tenant_immutable` on `resources`, `resource_holds`, `specialties`, `trainer_certifications`, `trainer_profiles`, `trainer_specialties` | `resource_holds_tenant_immutable`, `resource_holds_touch`, `resources_tenant_immutable`, `resources_touch`, `specialties_tenant_immutable`, `specialties_touch`, `trainer_certifications_tenant_immutable`, `trainer_certifications_touch`, `trainer_profiles_tenant_immutable`, `trainer_profiles_touch`, `trainer_specialties_tenant_immutable`, `trainer_specialties_touch` | **NEEDS-TEST (low)** | The shared trigger functions are asserted by name on other tables (`46_platform_admin_and_remaining.sql` lines 46-51); no `updated_at` assertion exists in tests 57 or 59, no tenant-change attempt in 57 and one in 59 (table not verified). RLS `WITH CHECK` is a second layer (author assertion). |
| 2 triggers: `audit_detail` | `specialties_audit_detail`, `trainer_specialties_audit_detail` | **NEEDS-TEST (low)** | TR-09c asserts that `security.specialty.*` rows exist; no assertion reads their `old_value`/`new_value`. |
| 9 CHECK constraints | `specialties_name_length_check`, `specialties_status_check`, `trainer_certifications_issuer_check`, `_number_check`, `_reason_check`, `_status_check`, `trainer_profiles_name_length_check`, `trainer_specialties_removed_check`, `_status_check` | **ACCEPTED-RISK (proposed)** | Behaviour is partly exercised by TR-05 and the certification tests (59 lines 206-246) but not mapped per constraint. |
| 4 indexes | `outbox_pending_idx`, `trainer_certifications_actor_idx`, `trainer_certifications_evidence_idx`, `trainer_profiles_photo_idx` | **ACCEPTED-RISK (proposed)** | No behavioural claim; `outbox_pending_idx` is the long-standing pinned limit (PG-05 known limit). |

## 8. Q4: formal evaluation of 1C-1 and 1C-3

| Question | 1C-1 (identity, `0006`) | 1C-3 (subscription, `0009`, with amendment `0008`) |
|---|---|---|
| Implementation complete | **Yes.** `0006_core_identity.sql`, `47_identity.sql` (80 assertions) | **Yes.** `0008`, `0009`; `49_platform_subscription.sql` (118), `49_authorization_amendment.sql` (8) |
| CI verification | **Yes, author's own run.** Run `46534592585`, commit `21d060abd2ff6579206d6acae3a443177a415f89`, `db` success, 23/23 steps, 203 assertions, read from the GitHub log | **Yes, author's own run.** Run `46555162702`, commit `9a38d38329468e6b02ddb01bc6821e7dba2c2d2d`, `db` success, 23/23 steps, 473 assertions |
| Current assertion coverage | Part of the 1,702 of runs `47011691499` and `47012752200` (verified, check 10) | same |
| Owner acceptance before this package | Accepted **provisionally** on 2026-12-01 01:26 "until the 1C-9 review pack" | **None recorded.** Gate: "Submitted as evidence; not accepted; provisional while this gate is open" |
| Material defect found by this audit | **None, in the author's judgement.** F9-03 and F9-07 touch 1C-1 objects; the whole-table grants are intentional and visible in `0006`, bounded by RLS and `forbid_tenant_change` | **None, in the author's judgement.** Documented scope limits only: no `PlatformPayment`, invoice lines or tax table; `apply_subscription` is destructive by design; `PAST_DUE` still entitles; blocking and limits are application duties; `platform_admin` can type an invoice number by hand |
| Independent review | **None** | **None** |
| Production ready | **No** (identity application layer, OTP, MFA recovery and platform-admin principals are not built; the gate says so) | **No** (application-layer enforcement of limits and suspension not built) |
| Decision under Q4 | Formal acceptance row **added** to the gate | Formal acceptance row **added** to the gate |

The Q4 condition "no material defect and the evidence supports it" is judged by the author as met for both; the owner may reject that judgement. Acceptance is recorded **under the owner's Q4 ruling** and is not inferred from later doses depending on these two. It is separate from the owner's final closure signature (section 14).

## 9. Q5: deferred-register reconciliation evidence

| Item | Owner wording (source) | Implementation and evidence | Reconciled status | Target |
|---|---|---|---|---|
| **D-16** | Option A, all ancestors ACTIVE (owner, 2026-12-03 00:17; `PROJECT-LOG.md` line 321) | `resource_holds_guard` and `resources_guard` apply the ancestor rule (`chk_q5.sh`); tests RC-03o (hold on a leaf refused when a middle ancestor is INACTIVE) and RC-03p (accepted again once every ancestor is ACTIVE) | **RESOLVED & IMPLEMENTED IN 1C-6** | n/a |
| **D-17** | Yes, `resource.hold.release` assigned to no default system role (same entry) | catalogue holds the code (1 row), `seed_system_roles` does not reference it (0); RC-01h | **RESOLVED & IMPLEMENTED IN 1C-6** | n/a |
| **D-18** | Direct insertion under a verified trusted actor with standard audit triggers, no extra SECURITY DEFINER function (same entry) | `resources_guard` and `resource_holds_guard` call `resource_require_actor`; audit triggers on both tables (7g); SECURITY DEFINER count is 6 and no definer is named for resources (`chk_q5.sh`); RC-01f | **RESOLVED & IMPLEMENTED IN 1C-6** | n/a |
| **17a** capacity column | Defer to D13 in 1E (same entry) | no `capacity` column on `core.resources` (count 0); RC-01i | **DEFERRED** (not implemented) | Phase 1E |
| **M-22a, M-22e, M-22f** | still open per the owner (00:17 entry) | descriptions and dependencies kept as in `PHASE-1C-7-REQUIREMENTS-PREP.md` lines 24, 28, 29 | **OPEN, target assigned** | NestJS P3 |

"Decision resolved" and "implemented" are the facts of the rows above. "Whole 1C-6 formally accepted" is a separate fact (owner, 2026-12-03 03:05, on the author's own CI runs and self-review, no independent review). Production activation of the Resource core stays blocked by D-6 and the F-5 application half. A target phase is a plan, not a status: nothing is marked implemented because a target was assigned.

## 10. Verified facts, author assertions, unresolved matters

**Verified facts** (read from the catalog, a file or GitHub in this audit): the numbers in checks 1-12 labelled VERIFIED; the CI table in section 5; the 1,702 count; the two RO-3d failures and that RO-3c passed in both; `HEAD` = `origin/main` = `41464e1`; the D-16/D-17/D-18/17a implementation evidence in section 9.

**Author assertions** (the owner may reject): the severity ratings and "blocks" readings in section 6; the classification of "require" versus "record" in check 6; the proposed ACCEPTED-RISK/NEEDS-TEST classes in section 7; the judgement of "no material defect" for 1C-1 and 1C-3; the hypothesis in F9-01.

**Unresolved matters:**

| ID | Matter |
|---|---|
| U-1 | Cause of the RO-3d failures |
| U-2 | Whether 7 of the 25 no-grant tables are covered by a generic DELETE test |
| U-3 | Doc comparison for DELETE and grants of 1C-5, 1C-6, `branches`, `idempotency_keys`, `sequence_counters` |
| U-4 | Why the base suite is 124 and not 123 |
| U-5 | Assertion counts of CI runs `46575387894`, `47006543417`, `47008699040` (success confirmed, counts not extracted) |
| U-6 | Whether the 20 tables without an actor trigger should require a verified actor |
| U-7 | Whether the audit probes of check 7 behave the same on the production host (they ran on local PostgreSQL 16.15 only) |

## 11. Limitations and unverified assumptions

1. **Self-audit.** The author built what it audited. Nothing here is independent.
2. **Local database only.** PostgreSQL 16.15 on a scratch cluster, run as superuser for migration, no PgBouncer, no managed host. Not evidence for the production host (D-6 stays open).
3. **CI-only items** (not reproduced): PG05-1 idempotent re-run, PG05-2 pooled migration, PG05-3 Prisma diff, `prisma validate`, pooled suite runs.
4. **Heuristics:** the permission-literal scan, the personal-text keyword scan and the DELETE-test search are text searches, not proofs.
5. **No behavioural re-execution of the full suite** was done locally in this audit; assertion counts are quoted from CI logs.
6. **READ COMMITTED** is assumed by every concurrency test; the verified actor in tests is the test-key path, not a production identity.
7. **Time-bound:** results describe `41464e1` and migrations `0001`-`0023` only.

## 12. Phase 1C closure checklist and handoff

### 12.1 Closure checklist (1C-1 to 1C-8, plus the 1C-9 package)

Columns: **Impl** = implementation status; **CI** = CI evidence (author's own run unless stated); **Owner** = owner acceptance as recorded; **Indep** = independent review; **Open findings** = findings of section 6 and register items that touch the dose; **Blockers** = what remains before production.

| Dose | Migrations | Impl | CI evidence | Owner acceptance (as recorded) | Indep | Open findings | Remaining blockers |
|---|---|---|---|---|---|---|---|
| 1C-1 identity | `0006` | Done | run 46534592585 / `21d060a` / 203 | Provisional 2026-12-01 01:26; formal row added under Q4 (this package) | None | F9-02, F9-03, F9-07 | identity application layer, OTP store, MFA recovery, platform-admin principals; Actor Issuer |
| 1C-2 authorisation | `0007`, `0008`, `0010` | Done | runs 46550505177 (347), 46555162702, 46558287893 | V1 baseline approved 2026-12-01 03:29; the 0010 addendum applied; no formal sign-off row | None | F9-02, F9-05 | first-owner bootstrap (F-4); Actor Issuer |
| 1C-3 subscription | `0009` | Done | run 46555162702 / `9a38d38` / 473 | None before this package; formal row added under Q4 | None | F9-02 | application enforcement of limits and suspension; `PlatformPayment` not built |
| 1C-4 person, consent, merge, F-5 database half | `0011`-`0017` | Done | runs 46558287893, 46575387894, 46689072578 (884), 46770742320 (997) | Accepted 2026-12-02 02:05/02:10 | None | F9-02, F9-04, F9-05 | Person merge/unmerge **not production-enabled** until the issuer, tenant-context enforcement and domain handlers exist |
| 1C-5 / 1C-5b employee, department scope | `0018`-`0020` | Done | runs 46781471828 (1,167), 46913516117 (1,307) | Accepted 2026-12-02 19:35 | **None evidenced** (owner's own note makes final acceptance subject to the independent review) | F9-02 | employee-management application permissions (Phase 2) |
| 1C-7 file metadata | `0021` | Done | run 46951553919 / `58c25cc` / 1,373 | Accepted as built 2026-12-02 23:56 | None | F9-02; M-22 open parts | storage provider, lifecycle and signed URL (NestJS P3) |
| 1C-6 resource core | `0022` | Done | runs 46997101333 (1,530), 47003370241 attempt 2 (1,560); attempt 1 and run 47015767001 failed at RO-3d | Accepted 2026-12-03 03:05 | None | **F9-01**, F9-02 | D-6; Actor Issuer; D13 release (X/Z/W) |
| 1C-8 trainer core | `0023` | Done | runs 47011691499, 47012752200 / 1,702 | Accepted 2026-12-03 03:55 | None | F9-02, F9-08 | provisional C8-9 defaults; TS-3j limit |
| 1C-9 closure package | none | **Delivered by this commit** (documentation only) | CI of the docs commit: see `docs/PROJECT-LOG.md` entry for 1C-9 | **Not accepted** | **None** | all of section 6 | owner review and signature |

### 12.2 Handoff matrix (ruling Q6: development handoff, not production approval)

Nothing below is unlocked by this package. It states what the owner may decide after reviewing it.

| Item | Development authorization | Production readiness | Required evidence | Independent review requirement | Current status |
|---|---|---|---|---|---|
| NestJS P0 foundation layer | May be authorised to plan and begin after the owner's closure signature; scope approved separately | Not ready | Owner signature (section 14); a separately approved P0 scope | Before any production use | **NOT UNLOCKED** (awaiting owner signature) |
| Authentication | Within P0, same condition | Not ready | P0 scope; tests against the identity tables of 1C-1 | Before production | **NOT UNLOCKED** |
| Tenant context (`withTenant`, retry) | Within P0, same condition | Not ready; R-02, R-05, PG-06, PG-07 open | closure of those items | Before production | **NOT UNLOCKED** |
| Tenant isolation enforcement | Within P0, same condition | Not ready | application tests over the checks 1, 2 and 4 properties | Before production | **NOT UNLOCKED** |
| Actor Issuer | Within P0, subject to a separately approved scope | **Strict production blocker** (F-5 application half) | issuer design, tests of impersonation, closure of F9-04 and F9-05 | **Required** | **NOT BUILT** |
| Phase 1D | May be authorised to plan and begin after the owner's closure signature | Not ready | owner rulings on X/Z/W and PG-06; decision on R-02/R-05 before a business module uses `withTenant` | Before production | **NOT UNLOCKED** |
| D-6 (`btree_gist`, grants, SECURITY DEFINER rules, PgBouncer on the real host) | Not a development blocker | **Strict production blocker** | verification on the actual target host (checks H-1 to H-8 of `D6-HOST-VERIFICATION-PLAN.md`; H-7 not run) | **Required** | **OPEN** |
| F-4 first-owner bootstrap | Not a development blocker | **Strict production blocker** | implemented and tested path for a new tenant | **Required** | **OPEN** |
| F-5 application half | Not a development blocker | **Strict production blocker** | see Actor Issuer | **Required** | **OPEN** |
| Person merge/unmerge activation | Not a development blocker | **Strict production blocker** | issuer, tenant-context enforcement, clinical and financial domain handlers | **Required** | **NOT PRODUCTION-ENABLED** |

## 13. INDEPENDENT REVIEW SIGN-OFF — UNCOMPLETED

> This section is **intentionally blank**. The author must not fill it. A reviewer who did not build Phase 1C completes it.

| Field | Entry |
|---|---|
| Independent reviewer name | |
| Review date | |
| Commit SHA reviewed | |
| Scope reviewed | |
| Findings and exceptions | |
| Reviewer decision | |
| Signature | |

## 14. OWNER FINAL PHASE 1C CLOSURE SIGNATURE — PENDING

> **PENDING.** Phase 1C is **not closed**. This package is the author's evidence for the owner's decision. Closure is the owner's act and is never claimed by the author.

| Field | Entry |
|---|---|
| Owner decision (close / close with conditions / do not close) | |
| Conditions or exceptions | |
| Date and time | |
| Owner signature | |


## Appendix A. Exact scripts (verbatim; they live in /tmp of the authoring workspace, not in the repository)

Run order: `a9_start.sh`, `a9_db.sh`, then the check scripts. Connection for all psql scripts: `PGHOST=/tmp PGPORT=5433 PGUSER=postgres`, database `a9_audit`. GitHub reads use `gh` authenticated for the repository.

### a9_start.sh

```bash
#!/bin/bash
# 1C-9 step 1: record the starting commit and working-tree state, confirm the plan and the migration list; inspect the scratch-DB helper.
cd /home/claude/arimasgym-platform
git fetch -q origin
echo "HEAD=$(git rev-parse HEAD)"; echo "origin/main=$(git rev-parse origin/main)"
git status --short; git log --oneline -4
ls db/migrations | wc -l; ls db/migrations | head -6; ls db/tests; ls db/ci
echo "--- helper"; cat /tmp/apply_c8_a.sh | head -20
echo "--- workflows"; ls .github/workflows
```

### a9_db.sh

```bash
#!/bin/bash
# 1C-9: confirm the remote head and apply migrations 0001..0023 to a FRESH scratch database a9_audit (scratch cluster /tmp/pg5433; no repository state changes).
cd /home/claude/arimasgym-platform
echo "remote main: $(git ls-remote origin main | cut -c1-40)"
export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
if ! psql -d postgres -Atc "select 1" >/dev/null 2>&1; then
  su postgres -c "/usr/lib/postgresql/16/bin/pg_ctl -D /tmp/pg5433 -o '-p 5433 -k /tmp -c listen_addresses=' -l /tmp/pg5433.log -w start" >/dev/null 2>&1
fi
psql -d postgres -Atc "select version()" | cut -c1-60
psql -d postgres -Atc "drop database if exists a9_audit" >/dev/null
psql -d postgres -Atc "create database a9_audit" >/dev/null
mkdir -p /tmp/a9; : > /tmp/a9/apply.log
cd db
for f in migrations/0*.sql; do
  if out=$(psql -d a9_audit -v ON_ERROR_STOP=1 -q -f "$f" 2>&1); then echo "APPLIED $f" >> /tmp/a9/apply.log
  else echo "FAILED $f"; echo "$out" | head -10; exit 1; fi
done
wc -l < /tmp/a9/apply.log; tail -2 /tmp/a9/apply.log
psql -d a9_audit -Atc "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind in ('r','p') and n.nspname in ('core','security','platform','public')"
```

### chk_1_5.sql

```sql
\pset pager off
\pset null '-'
\echo ===== CHECK 1: tenant isolation (RLS ENABLE + FORCE + tenant_isolation policy)
\echo -- 1a. counts over all 50 core tables
WITH t AS (
 SELECT c.oid, c.relname, c.relrowsecurity rls, c.relforcerowsecurity frls,
  EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped) has_tid,
  EXISTS(SELECT 1 FROM pg_policy p WHERE p.polrelid=c.oid AND p.polname='tenant_isolation') has_pol
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='core' AND c.relkind IN ('r','p'))
SELECT count(*) AS tables,
 count(*) FILTER (WHERE has_tid) AS with_tenant_id,
 count(*) FILTER (WHERE has_tid AND rls AND frls AND has_pol) AS tid_full_rls_policy,
 count(*) FILTER (WHERE has_tid AND NOT (rls AND frls AND has_pol)) AS tid_MISSING_something,
 count(*) FILTER (WHERE NOT has_tid) AS without_tenant_id,
 count(*) FILTER (WHERE NOT has_tid AND rls AND frls) AS no_tid_but_forced_rls,
 count(*) FILTER (WHERE NOT has_tid AND NOT rls) AS no_tid_no_rls
FROM t;
\echo -- 1b. every table WITHOUT a tenant_id (the exceptions), with RLS state
SELECT c.relname, c.relrowsecurity AS rls, c.relforcerowsecurity AS force_rls,
  (SELECT string_agg(p.polname,',') FROM pg_policy p WHERE p.polrelid=c.oid) AS policies
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='core' AND c.relkind IN ('r','p')
 AND NOT EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped)
ORDER BY 1;
\echo -- 1c. tenant_isolation policy: roles it applies to and command, for tenant_id tables (grouped)
SELECT p.polcmd AS cmd, (SELECT string_agg(CASE WHEN r=0 THEN 'PUBLIC' ELSE (SELECT rolname FROM pg_roles WHERE oid=r) END, ',') FROM unnest(p.polroles) r) AS roles, count(*)
FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='core' AND p.polname='tenant_isolation' GROUP BY 1,2 ORDER BY 1,2;
\echo -- 1d. all policies that are NOT named tenant_isolation
SELECT c.relname, p.polname, p.polcmd FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='core' AND p.polname<>'tenant_isolation' ORDER BY 1,2;

\echo ===== CHECK 2: foreign keys between tenant tables
WITH tt AS (SELECT c.oid FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='core' AND c.relkind IN ('r','p') AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped)),
 fk AS (SELECT con.conname, con.conrelid, con.confrelid, con.conkey, con.confkey,
   (SELECT array_agg(a.attname ORDER BY k.ord) FROM unnest(con.conkey) WITH ORDINALITY k(attnum,ord) JOIN pg_attribute a ON a.attrelid=con.conrelid AND a.attnum=k.attnum) cols,
   (SELECT array_agg(a.attname ORDER BY k.ord) FROM unnest(con.confkey) WITH ORDINALITY k(attnum,ord) JOIN pg_attribute a ON a.attrelid=con.confrelid AND a.attnum=k.attnum) refcols
  FROM pg_constraint con WHERE con.contype='f' AND con.conrelid IN (SELECT oid FROM tt) AND con.confrelid IN (SELECT oid FROM tt))
SELECT count(*) AS fk_between_tenant_tables,
 count(*) FILTER (WHERE 'tenant_id'=ANY(cols) AND 'tenant_id'=ANY(refcols) AND cardinality(cols)>=2) AS composite_with_tenant_id,
 count(*) FILTER (WHERE NOT ('tenant_id'=ANY(cols) AND 'tenant_id'=ANY(refcols) AND cardinality(cols)>=2)) AS NOT_composite
FROM fk;
\echo -- 2b. the non-composite ones, listed
WITH tt AS (SELECT c.oid FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='core' AND c.relkind IN ('r','p') AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped))
SELECT con.conrelid::regclass AS referencing, con.conname, con.confrelid::regclass AS referenced,
 (SELECT string_agg(a.attname,',') FROM unnest(con.conkey) k JOIN pg_attribute a ON a.attrelid=con.conrelid AND a.attnum=k) AS cols,
 (SELECT string_agg(a.attname,',') FROM unnest(con.confkey) k JOIN pg_attribute a ON a.attrelid=con.confrelid AND a.attnum=k) AS refcols
FROM pg_constraint con WHERE con.contype='f' AND con.conrelid IN (SELECT oid FROM tt) AND con.confrelid IN (SELECT oid FROM tt)
 AND NOT (EXISTS(SELECT 1 FROM unnest(con.conkey) k JOIN pg_attribute a ON a.attrelid=con.conrelid AND a.attnum=k WHERE a.attname='tenant_id') AND cardinality(con.conkey)>=2)
ORDER BY 1,2;
\echo -- 2c. FKs from a tenant table to a NON-tenant table (reference/catalogue), count and list
SELECT con.conrelid::regclass AS referencing, con.conname, con.confrelid::regclass AS referenced
FROM pg_constraint con WHERE con.contype='f' AND con.connamespace='core'::regnamespace
 AND con.conrelid IN (SELECT c.oid FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped))
 AND con.confrelid NOT IN (SELECT c.oid FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped))
ORDER BY 1,2;

\echo ===== CHECK 3: delete / append-only
\echo -- 3a. per table: DELETE grant to app_runtime / platform_admin, and whether a trigger blocks delete (core.forbid_mutation)
SELECT c.relname,
 has_table_privilege('app_runtime',c.oid,'DELETE') AS rt_delete,
 has_table_privilege('platform_admin',c.oid,'DELETE') AS pa_delete,
 has_table_privilege('app_runtime',c.oid,'TRUNCATE') AS rt_trunc,
 EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_mutation' AND (t.tgtype & 8)=8) AS delete_blocked_by_trigger,
 EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_mutation' AND (t.tgtype & 16)=16) AS update_blocked_by_trigger
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p')
ORDER BY 2 DESC, 3 DESC, 1;
\echo -- 3b. summary
SELECT count(*) tables,
 count(*) FILTER (WHERE has_table_privilege('app_runtime',c.oid,'DELETE')) rt_can_delete,
 count(*) FILTER (WHERE has_table_privilege('platform_admin',c.oid,'DELETE')) pa_can_delete,
 count(*) FILTER (WHERE has_table_privilege('app_runtime',c.oid,'TRUNCATE') OR has_table_privilege('platform_admin',c.oid,'TRUNCATE')) any_truncate,
 count(*) FILTER (WHERE EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_mutation' AND (t.tgtype & 8)=8)) with_delete_block_trigger,
 count(*) FILTER (WHERE NOT has_table_privilege('app_runtime',c.oid,'DELETE') AND NOT has_table_privilege('platform_admin',c.oid,'DELETE') AND NOT EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_mutation' AND (t.tgtype & 8)=8)) no_grant_no_trigger
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p');

\echo ===== CHECK 4: grants of app_runtime and platform_admin
\echo -- 4a. table-level privileges (any whole-table INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER) per role, count of tables
SELECT r.rolname,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'SELECT')) sel,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'INSERT')) ins,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'UPDATE')) upd_whole_table,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'DELETE')) del,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'TRUNCATE')) trunc,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'REFERENCES')) refs,
 count(*) FILTER (WHERE has_table_privilege(r.rolname,c.oid,'TRIGGER')) trig
FROM pg_class c, pg_roles r WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND r.rolname IN ('app_runtime','platform_admin','app_relay','app_reporting') GROUP BY 1 ORDER BY 1;
\echo -- 4b. app_runtime / platform_admin: tables where UPDATE is whole-table (not column-level)
SELECT r.rolname, c.relname FROM pg_class c, pg_roles r WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND r.rolname IN ('app_runtime','platform_admin') AND has_table_privilege(r.rolname,c.oid,'UPDATE') ORDER BY 1,2;
\echo -- 4c. column-level UPDATE: count of tables and columns per role (from has_column_privilege, excluding whole-table)
SELECT r.rolname, count(DISTINCT c.oid) tables_with_col_update, count(*) cols
FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped, pg_roles r
WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND r.rolname IN ('app_runtime','platform_admin')
 AND has_column_privilege(r.rolname,c.oid,a.attnum,'UPDATE') AND NOT has_table_privilege(r.rolname,c.oid,'UPDATE') GROUP BY 1 ORDER BY 1;
\echo -- 4d. app_runtime column-level UPDATE list per table
SELECT c.relname, string_agg(a.attname,',' ORDER BY a.attnum) updatable_cols
FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND has_column_privilege('app_runtime',c.oid,a.attnum,'UPDATE') AND NOT has_table_privilege('app_runtime',c.oid,'UPDATE') GROUP BY 1 ORDER BY 1;
\echo -- 4e. app_runtime: tables with NO privilege at all, and tables with INSERT
SELECT 'no_priv' AS k, string_agg(c.relname,',' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND NOT (has_table_privilege('app_runtime',c.oid,'SELECT') OR has_table_privilege('app_runtime',c.oid,'INSERT') OR has_table_privilege('app_runtime',c.oid,'UPDATE') OR has_table_privilege('app_runtime',c.oid,'DELETE'))
UNION ALL SELECT 'select_only', string_agg(c.relname,',' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND has_table_privilege('app_runtime',c.oid,'SELECT') AND NOT has_table_privilege('app_runtime',c.oid,'INSERT') AND NOT has_table_privilege('app_runtime',c.oid,'UPDATE') AND NOT has_table_privilege('app_runtime',c.oid,'DELETE')
UNION ALL SELECT 'has_insert', string_agg(c.relname,',' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND has_table_privilege('app_runtime',c.oid,'INSERT');
\echo -- 4f. platform_admin table privileges per table (non-SELECT)
SELECT c.relname, concat_ws(',', CASE WHEN has_table_privilege('platform_admin',c.oid,'INSERT') THEN 'INSERT' END, CASE WHEN has_table_privilege('platform_admin',c.oid,'UPDATE') THEN 'UPDATE' END, CASE WHEN has_table_privilege('platform_admin',c.oid,'DELETE') THEN 'DELETE' END) AS privs
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND (has_table_privilege('platform_admin',c.oid,'INSERT') OR has_table_privilege('platform_admin',c.oid,'UPDATE') OR has_table_privilege('platform_admin',c.oid,'DELETE')) ORDER BY 1;
\echo -- 4g. function EXECUTE: functions executable by PUBLIC
SELECT count(*) AS core_functions, count(*) FILTER (WHERE has_function_privilege('public',p.oid,'EXECUTE')) AS executable_by_public, count(*) FILTER (WHERE has_function_privilege('app_runtime',p.oid,'EXECUTE')) AS executable_by_app_runtime FROM pg_proc p WHERE p.pronamespace='core'::regnamespace;

\echo ===== CHECK 5: SECURITY DEFINER inventory
SELECT p.proname, pg_get_userbyid(p.proowner) AS owner, p.prosecdef AS secdef, coalesce(array_to_string(p.proconfig,';'),'-') AS config,
 has_function_privilege('public',p.oid,'EXECUTE') AS public_exec,
 (SELECT string_agg(r.rolname,',' ORDER BY r.rolname) FROM pg_roles r WHERE r.rolname IN ('app_runtime','platform_admin','app_relay','app_reporting','app_migrator') AND has_function_privilege(r.rolname,p.oid,'EXECUTE')) AS exec_roles
FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.prosecdef ORDER BY 1;
\echo -- 5b. SECURITY DEFINER anywhere outside core
SELECT n.nspname, p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE p.prosecdef AND n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname<>'core';
\echo -- 5c. SECURITY DEFINER functions lacking a pinned search_path
SELECT p.proname FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.prosecdef AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig,'{}')) c WHERE c LIKE 'search_path=%');
```

### chk_4g.sql

```sql
\pset pager off
\echo -- 4g-list: core functions executable by PUBLIC (name, kind, secdef, returns)
SELECT p.proname, p.prokind, p.prosecdef, pg_get_function_result(p.oid) AS returns, pg_get_userbyid(p.proowner) AS owner
FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND has_function_privilege('public',p.oid,'EXECUTE') ORDER BY 1;
\echo -- 4h: functions app_runtime can execute (names)
SELECT string_agg(p.proname,',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND has_function_privilege('app_runtime',p.oid,'EXECUTE') AND NOT has_function_privilege('public',p.oid,'EXECUTE');
```

### chk_6_8.sql

```sql
\pset pager off
\pset null '-'
\echo ===== CHECK 4i: tenant_id immutability trigger on the 8 whole-table-UPDATE tables
SELECT c.relname, EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_tenant_change') AS forbid_tenant_change
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relname IN ('branches','idempotency_keys','mfa_factors','mobile_devices','sequence_counters','sessions','user_credentials','users') ORDER BY 1;
\echo -- 4j: tenant tables that lack a forbid_tenant_change trigger (any table with tenant_id)
SELECT c.relname FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p')
 AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped)
 AND NOT EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.proname='forbid_tenant_change') ORDER BY 1;

\echo ===== CHECK 6: trusted actor (F-5) guard references
\echo -- 6a. functions whose body references the actor guards
SELECT p.proname, p.prosecdef AS secdef,
  (p.prosrc ~ 'resource_require_actor') AS calls_resource_require_actor,
  (p.prosrc ~ 'verified_actor') AS calls_verified_actor,
  (p.prosrc ~ 'current_actor_id') AS calls_current_actor_id,
  (p.prosrc ~ 'assume_actor') AS calls_assume_actor
FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.prosrc ~ 'resource_require_actor|verified_actor|current_actor_id|assume_actor' ORDER BY 1;
\echo -- 6b. tables with app_runtime INSERT or UPDATE, and whether any trigger function on the table references an actor guard
SELECT c.relname,
  has_table_privilege('app_runtime',c.oid,'INSERT') AS rt_insert,
  (has_table_privilege('app_runtime',c.oid,'UPDATE') OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege('app_runtime',c.oid,a.attnum,'UPDATE'))) AS rt_update,
  (SELECT string_agg(DISTINCT p.proname, ',') FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.prosrc ~ 'resource_require_actor|verified_actor|current_actor_id|person_operation_audit|record_actor') AS trigger_fns_with_actor_guard
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p')
 AND (has_table_privilege('app_runtime',c.oid,'INSERT') OR has_table_privilege('app_runtime',c.oid,'UPDATE') OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege('app_runtime',c.oid,a.attnum,'UPDATE')))
ORDER BY 4 NULLS FIRST, 1;
\echo -- 6c. the guard functions' definitions (first 6 lines each)
SELECT p.proname, left(regexp_replace(p.prosrc, E'\\s+', ' ', 'g'), 330) AS body_head FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.proname IN ('resource_require_actor','verified_actor','current_actor_id','assume_actor') ORDER BY 1;

\echo ===== CHECK 7: audit coverage
\echo -- 7a. audit_log columns
SELECT a.attname, format_type(a.atttypid,a.atttypmod) FROM pg_attribute a WHERE a.attrelid='core.audit_log'::regclass AND a.attnum>0 AND NOT a.attisdropped ORDER BY a.attnum;
\echo -- 7b. functions/triggers that INSERT INTO core.audit_log
SELECT p.proname, p.prosecdef, (SELECT string_agg(DISTINCT c.relname, ',') FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid WHERE t.tgfoid=p.oid AND NOT t.tgisinternal) AS attached_to
FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.prosrc ~* 'insert\s+into\s+core\.audit_log|insert\s+into\s+audit_log' ORDER BY 1;
\echo -- 7c. distinct audit action strings emitted inside core function bodies (literal 2nd argument pattern)
SELECT DISTINCT m[1] AS action FROM pg_proc p, LATERAL regexp_matches(p.prosrc, '''([A-Z][A-Z0-9_]+\.[A-Za-z0-9_.]+|[a-z_]+\.[a-z_.]+)''', 'g') m
WHERE p.pronamespace='core'::regnamespace AND p.prosrc ~* 'audit_log' ORDER BY 1;
\echo -- 7d. audit_log: privileges
SELECT r.rolname, has_table_privilege(r.rolname,'core.audit_log','INSERT') ins, has_table_privilege(r.rolname,'core.audit_log','UPDATE') upd, has_table_privilege(r.rolname,'core.audit_log','DELETE') del, has_table_privilege(r.rolname,'core.audit_log','SELECT') sel FROM pg_roles r WHERE r.rolname IN ('app_runtime','platform_admin','app_relay','app_reporting') ORDER BY 1;
\echo -- 7e. audit-writing function bodies that mention personal-text keys in the details object
SELECT p.proname, array_remove(ARRAY[
  CASE WHEN p.prosrc ~* 'phone' THEN 'phone' END, CASE WHEN p.prosrc ~* 'email' THEN 'email' END,
  CASE WHEN p.prosrc ~* 'display_name' THEN 'display_name' END, CASE WHEN p.prosrc ~* 'name_ar|name_en' THEN 'name_ar/en' END,
  CASE WHEN p.prosrc ~* 'bio_' THEN 'bio' END, CASE WHEN p.prosrc ~* 'national_id' THEN 'national_id' END], NULL) AS personal_keywords_in_body
FROM pg_proc p WHERE p.pronamespace='core'::regnamespace AND p.prosrc ~* 'audit_log|record_actor_assertion_event|person_operation_audit' ORDER BY 1;
\echo -- 7f. tables whose changes are expected to be audited (mutable tenant tables) vs audit-emitting trigger count
SELECT count(*) FILTER (WHERE EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid WHERE t.tgrelid=c.oid AND NOT t.tgisinternal AND p.prosrc ~* 'audit_log|person_operation_audit|record_actor_assertion_event')) AS tables_with_audit_trigger, count(*) AS tenant_tables
FROM pg_class c WHERE c.relnamespace='core'::regnamespace AND c.relkind IN ('r','p') AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped);
\echo -- 7g. tables that have an audit trigger
SELECT c.relname, string_agg(DISTINCT p.proname, ',') FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_proc p ON p.oid=t.tgfoid WHERE c.relnamespace='core'::regnamespace AND NOT t.tgisinternal AND p.prosrc ~* 'audit_log|person_operation_audit|record_actor_assertion_event' GROUP BY 1 ORDER BY 1;

\echo ===== CHECK 8: permission catalogue
SELECT code FROM core.permissions ORDER BY 1;
SELECT count(*) AS permission_rows FROM core.permissions;
\echo -- 8b. permission codes referenced as literals in function bodies
SELECT DISTINCT m[1] AS code, p.proname FROM pg_proc p, LATERAL regexp_matches(p.prosrc, '''([a-z_]+\.[a-z_]+)''', 'g') m
WHERE p.pronamespace='core'::regnamespace AND m[1] IN (SELECT code FROM core.permissions) ORDER BY 1,2;
\echo -- 8c. role_permissions / plan_permissions / tenant_permissions row counts in a fresh DB (seed)
SELECT (SELECT count(*) FROM core.plan_permissions) plan_permissions, (SELECT count(*) FROM core.tenant_permissions) tenant_permissions, (SELECT count(*) FROM core.role_permissions) role_permissions, (SELECT count(*) FROM core.roles) roles;
```

### chk7b.sql

```sql
\pset pager off
\pset tuples_only on
\pset format unaligned
\echo ##### person_operation_audit
SELECT prosrc FROM pg_proc WHERE pronamespace='core'::regnamespace AND proname='person_operation_audit';
\echo ##### trainer_audit_detail
SELECT prosrc FROM pg_proc WHERE pronamespace='core'::regnamespace AND proname='trainer_audit_detail';
\echo ##### resource_audit_detail
SELECT prosrc FROM pg_proc WHERE pronamespace='core'::regnamespace AND proname='resource_audit_detail';
\echo ##### person_unmerge_execute: lines mentioning phone or audit
SELECT line FROM pg_proc p, LATERAL unnest(string_to_array(p.prosrc, E'\n')) line WHERE p.pronamespace='core'::regnamespace AND p.proname='person_unmerge_execute' AND (line ~* 'phone|audit|details');
```

### chk7c.sql

```sql
\pset pager off
\echo -- 7h: audit_log policies (roles and command)
SELECT p.polname, p.polcmd, (SELECT string_agg(CASE WHEN r=0 THEN 'PUBLIC' ELSE (SELECT rolname FROM pg_roles WHERE oid=r) END, ',') FROM unnest(p.polroles) r) roles, pg_get_expr(p.polwithcheck, p.polrelid) AS with_check
FROM pg_policy p WHERE p.polrelid='core.audit_log'::regclass ORDER BY 1;
\echo -- 7i: behavioural probe in a rolled-back transaction: can app_runtime insert into audit_log directly?
BEGIN;
INSERT INTO core.tenants (id, slug, name, status) SELECT gen_random_uuid(), 'a9probe', 'a9 probe', 'ACTIVE' WHERE EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='core' AND table_name='tenants' AND column_name='slug');
ROLLBACK;
\echo -- 7j: resource_holds.release_reason and trainer/other free-text columns: check constraints
SELECT conrelid::regclass AS tbl, conname, pg_get_constraintdef(oid) FROM pg_constraint WHERE connamespace='core'::regnamespace AND contype='c' AND pg_get_constraintdef(oid) ~ 'release_reason|revoked_reason|delete_reason|termination_reason' ORDER BY 1,2;
```

### chk7d.sql

```sql
\pset pager off
\echo -- probe: as app_runtime, insert an audit row with a forged actor_id (rolled back, scratch DB only)
BEGIN;
DO $$
DECLARE t uuid := gen_random_uuid();
BEGIN
  INSERT INTO core.tenants (id, slug, legal_name, name_en, reporting_currency) VALUES (t, 'a9probe', 'a9probe', 'A9', 'EGP');
  PERFORM set_config('app.tenant_id', t::text, true);
  SET LOCAL ROLE app_runtime;
  BEGIN
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
      VALUES (t, 'USER', gen_random_uuid(), 'a9.forged', 'probe', gen_random_uuid(), '{}'::jsonb);
    RAISE NOTICE 'PROBE-RESULT: app_runtime INSERT into core.audit_log with a free actor_id SUCCEEDED';
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'PROBE-RESULT: app_runtime INSERT into core.audit_log REFUSED: %', SQLERRM;
  END;
END $$;
ROLLBACK;
```

### chk9.sh

```bash
#!/bin/bash
# Check 9: reproduce PG05-4 / PG05-4b / PR-1 procedures against the scratch DB a9_audit (read-only queries; files written under /tmp/a9/out only)
cd /home/claude/arimasgym-platform
export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
O=/tmp/a9/out/chk9; mkdir -p $O
echo "== PG05-4 (local reproduction) inventory vs pinned list"
psql -v ON_ERROR_STOP=1 -qAt -d a9_audit -f db/ci/unmodelled_inventory.sql | LC_ALL=C sort > $O/inventory.txt
echo "inventory lines: $(wc -l < $O/inventory.txt)"
if diff $O/inventory.txt db/ci/unmodelled-objects.expected > $O/inventory.diff; then echo "RESULT PG05-4(local): inventory EQUALS the pinned list"; else echo "RESULT PG05-4(local): DIFFERS"; head -20 $O/inventory.diff; fi
echo "== PG05-4b (local reproduction) coverage"
awk -F'|' '{k=$1"|"$2; if ($1=="grant") {split($3,a,":"); k=k"|"a[1]} print k}' $O/inventory.txt | LC_ALL=C sort -u > $O/keys.txt
covered=0; uncovered=0; : > $O/uncovered.txt; : > $O/problems.txt
while IFS= read -r key; do
  line=$(grep -F -- "$key=" db/ci/unmodelled-coverage.map | head -1)
  if [ -z "$line" ]; then echo "NO-ENTRY $key" >> $O/problems.txt; continue; fi
  ids=${line#*=}
  if [ "$ids" = "UNCOVERED" ]; then uncovered=$((uncovered+1)); echo "$key" >> $O/uncovered.txt; continue; fi
  ok=1
  for id in ${ids//,/ }; do grep -rqE "[' ]$id[ :]" db/tests || { echo "MISSING-TEST $id for $key" >> $O/problems.txt; ok=0; }; done
  [ "$ok" -eq 1 ] && covered=$((covered+1))
done < $O/keys.txt
echo "RESULT PG05-4b(local): objects=$(wc -l < $O/keys.txt) covered_by_named_test=$covered uncovered=$uncovered problems=$(wc -l < $O/problems.txt)"
echo "== the UNCOVERED objects"
cat $O/uncovered.txt
echo "== PR-1 (local): SQL-authoritative objects vs pin"
psql -v ON_ERROR_STOP=1 -qAt -d a9_audit -f db/ci/sql_authoritative_objects.sql | LC_ALL=C sort > $O/sqlauth.txt
if diff $O/sqlauth.txt <(LC_ALL=C sort db/ci/sql-authoritative-constraints.expected) > $O/sqlauth.diff; then echo "RESULT PR-1(local): live SQL-authoritative objects EQUAL the pinned list ($(wc -l < $O/sqlauth.txt) lines)"; else echo "PR-1(local) DIFFERS"; head $O/sqlauth.diff; fi
echo "== PR-2 (local): soft person reference candidates vs reviewed list"
psql -v ON_ERROR_STOP=1 -qAt -d a9_audit -f db/ci/soft_reference_candidates.sql | LC_ALL=C sort > $O/cand.txt
echo "candidates=$(wc -l < $O/cand.txt)"
echo "unregistered=$(psql -qAt -d a9_audit -c 'SELECT count(*) FROM core.unregistered_person_references()') stale=$(psql -qAt -d a9_audit -c 'SELECT count(*) FROM core.stale_person_registry_entries()')"
```

### chk10_12.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
O=/tmp/a9/out; mkdir -p $O
echo "===== CHECK 11a: migration files and numbering"
ls db/migrations/*.sql | wc -l
ls db/migrations/*.sql | sed -E 's#.*/([0-9]{4})_.*#\1#' | awk 'BEGIN{p=0;gaps=0}{n=$1+0; if(n!=p+1){gaps++; print "GAP before " $1} p=n}END{print "last=" p " gaps=" gaps}'
ls db/migrations/*.sql | sed -E 's#.*/##' | tr '\n' ' '; echo
echo "===== CHECK 11b: FK edge ordering (referenced table created in a migration <= referencing table's migration)"
psql -qAt -d a9_audit -c "SELECT conrelid::regclass::text||'|'||confrelid::regclass::text FROM pg_constraint WHERE contype='f' AND connamespace='core'::regnamespace ORDER BY 1" | sed 's/core\.//g' > $O/fk_edges.txt
wc -l < $O/fk_edges.txt
: > $O/fk_order.txt; bad=0
while IFS='|' read -r a b; do
  ma=$(grep -lE "CREATE TABLE (IF NOT EXISTS )?core\.$a( |\()" db/migrations/*.sql | head -1 | sed -E 's#.*/([0-9]{4})_.*#\1#')
  mb=$(grep -lE "CREATE TABLE (IF NOT EXISTS )?core\.$b( |\()" db/migrations/*.sql | head -1 | sed -E 's#.*/([0-9]{4})_.*#\1#')
  if [ -z "$ma" ] || [ -z "$mb" ]; then echo "UNMAPPED $a($ma) -> $b($mb)" >> $O/fk_order.txt; continue; fi
  if [ "$mb" -gt "$ma" ]; then echo "VIOLATION $a(0$ma) references $b(0$mb)" >> $O/fk_order.txt; bad=$((bad+1)); fi
done < $O/fk_edges.txt
echo "FK edges checked=$(wc -l < $O/fk_edges.txt) violations=$bad unmapped=$(grep -c UNMAPPED $O/fk_order.txt)"
grep UNMAPPED $O/fk_order.txt | head
echo "cross-migration FK edges (referenced table from an EARLIER migration), count:"
while IFS='|' read -r a b; do
  ma=$(grep -lE "CREATE TABLE (IF NOT EXISTS )?core\.$a( |\()" db/migrations/*.sql | head -1 | sed -E 's#.*/([0-9]{4})_.*#\1#')
  mb=$(grep -lE "CREATE TABLE (IF NOT EXISTS )?core\.$b( |\()" db/migrations/*.sql | head -1 | sed -E 's#.*/([0-9]{4})_.*#\1#')
  [ -n "$ma" ] && [ -n "$mb" ] && [ "$ma" != "$mb" ] && echo "$ma $a -> $mb $b"
done < $O/fk_edges.txt | sort > $O/fk_cross.txt; wc -l < $O/fk_cross.txt
echo "===== CHECK 12: concurrency tests: connection statement in each header"
for f in 50_sequence_concurrency.sh 51_person_merge_concurrency.sh 52_registry_runtime_privileges.sh 55_scope_lock_concurrency.sh 58_resource_overlap_concurrency.sh 60_trainer_concurrency.sh; do
  echo "--- $f"; sed -n 1,14p db/tests/$f | grep -n -i "direct\|pooled\|pgbouncer\|pool\|connection\|session" | cut -c1-260
done
echo "===== run_tests.sh: how .sh tests are run through the pooled variants"
grep -n -i "\.sh\|pooled\|PGPORT\|direct" db/run_tests.sh | cut -c1-220 | head -30
```

### chk10.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
L=/tmp/a9/run_47011691499.log
echo "===== CHECK 10: per-test-file assertion counts (run 47011691499, commit b8154ec), first suite run (direct)"
grep -oE "TEST-FILE tests/[A-Za-z0-9_]+\.(sql|sh) pass=[0-9]+ fail=[0-9]+" $L | awk '!seen[$2]++' > /tmp/a9/out/testfiles_direct.txt
cat /tmp/a9/out/testfiles_direct.txt
echo "distinct files: $(wc -l < /tmp/a9/out/testfiles_direct.txt); sum of pass: $(awk '{split($3,a,"=");s+=a[2]}END{print s}' /tmp/a9/out/testfiles_direct.txt)"
echo "--- all TEST-FILE lines identical across the three suite runs?"
grep -oE "TEST-FILE tests/[A-Za-z0-9_]+\.(sql|sh) pass=[0-9]+ fail=[0-9]+" $L | sort | uniq -c | awk '$1!=3{print "NOT x3: " $0}' | head
echo "--- header line of each test file"
for f in db/tests/*; do printf "%s :: " "$(basename $f)"; sed -n '1,4p' $f | grep -m1 -E "^(--|#) *[0-9]{2}" | cut -c1-170; done
echo "--- required ids total"
grep -vc "^#" db/ci/required-test-ids.expected
```

### chk_q5.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
echo "=== 17a: capacity column on core.resources (expect 0)"
psql -qAt -d a9_audit -c "SELECT count(*) FROM information_schema.columns WHERE table_schema='core' AND table_name='resources' AND column_name ILIKE '%capacity%'"
echo "=== D-17: resource.hold.release in permissions and in seed_system_roles body (expect 1 and 0)"
psql -qAt -d a9_audit -c "SELECT count(*) FROM core.permissions WHERE code='resource.hold.release'"
psql -qAt -d a9_audit -c "SELECT count(*) FROM pg_proc WHERE proname='seed_system_roles' AND prosrc LIKE '%resource.hold.release%'"
echo "=== D-18: SECURITY DEFINER count (expect 6, no 7th) and any resource-named definer"
psql -qAt -d a9_audit -c "SELECT count(*), count(*) FILTER (WHERE proname ILIKE '%resource%' OR proname ILIKE '%hold%') FROM pg_proc WHERE pronamespace='core'::regnamespace AND prosecdef"
echo "=== D-16 A: ancestor ACTIVE rule present in resource_holds_guard / resources_guard"
psql -qAt -d a9_audit -c "SELECT proname, prosrc ~* 'ancestor|parent' AS mentions_parent FROM pg_proc WHERE pronamespace='core'::regnamespace AND proname IN ('resource_holds_guard','resources_guard') ORDER BY 1"
echo "=== owner 1C-6 authorisation entry in log"
grep -n -i "1C-6" docs/PROJECT-LOG.md | grep -i "authori" | cut -c1-520 | head -5
echo "=== test ids of D-16/D-17/D-18 behaviour in 57"
grep -o "RC-[0-9]*[a-z]* [^']\{0,110\}" db/tests/57_resource_core.sql | grep -i "ancestor\|release permission\|hold.release\|capacity\|definer" | head -8
```

### extras.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
O=/tmp/a9/out
{
echo "=== E1 policy expression uniformity (tenant_isolation on tenant_id tables)"
psql -qAt -d a9_audit -c "SELECT pg_get_expr(p.polqual,p.polrelid) AS using_expr, pg_get_expr(p.polwithcheck,p.polrelid) AS check_expr, p.polcmd, count(*) FROM pg_policy p WHERE p.polname='tenant_isolation' AND p.polrelid::regclass::text<>'core.tenants' GROUP BY 1,2,3 ORDER BY 4 DESC"
echo "=== E2 SECURITY DEFINER bodies: dynamic SQL (EXECUTE) present?"
psql -qAt -d a9_audit -c "SELECT proname, prosrc ~* '\mEXECUTE\M' AS has_execute FROM pg_proc WHERE pronamespace='core'::regnamespace AND prosecdef ORDER BY 1"
echo "=== E3 PR-1 pinned kinds"
cut -d'|' -f1 db/ci/sql-authoritative-constraints.expected | sort | uniq -c
echo "=== E4 per-table DELETE refusal tests (count of 'DELETE FROM core.<t>' in db/tests)"
for t in $(psql -qAt -d a9_audit -c "SELECT relname FROM pg_class WHERE relnamespace='core'::regnamespace AND relkind IN ('r','p') ORDER BY 1"); do
  n=$(grep -c -i "DELETE FROM core\.$t\b" db/tests/*.sql db/tests/*.sh 2>/dev/null | awk -F: '{s+=$2}END{print s+0}')
  echo "$t $n"
done | awk '{printf "%s=%s ", $1, $2} END{print ""}'
echo "=== E5 docs: verified-actor statements per dose doc"
grep -n -i "verified actor\|trusted actor\|resource_require_actor" docs/phase-1c/EMPLOYEE-CORE.md docs/phase-1c/RESOURCE-CORE.md docs/phase-1c/TRAINER-CORE.md | cut -c1-260 | head -14
} 2>&1 | tee $O/extras.txt
```

### ci_list.sh

```bash
#!/bin/bash
# List db-ci runs with SHA/conclusion/attempt so the cited runs can be checked against GitHub's own records.
cd /home/claude/arimasgym-platform
gh run list --workflow db-ci.yml --limit 100 --json databaseId,headSha,conclusion,status,createdAt,attempt,displayTitle \
  --jq '.[]|"\(.databaseId) \(.headSha[0:7]) \(.status)/\(.conclusion) att=\(.attempt) \(.createdAt[0:16]) \(.displayTitle[0:70])"' > /tmp/a9/ci_runs.txt
wc -l /tmp/a9/ci_runs.txt
head -40 /tmp/a9/ci_runs.txt
echo "--- cited runs present?"
for r in 46534592585 46550505177 46555162702 46558287893 46689072578 47003370241 47011691499 47012752200; do grep -c "^$r" /tmp/a9/ci_runs.txt | sed "s/^/$r: /"; done
```

### ci_doses.sh

```bash
#!/bin/bash
# For each cited run: full SHA, status, attempt, step counts, RESULT/REQUIRED-IDS lines and the test-58 TEST-FILE line, straight from GitHub's records and logs.
cd /home/claude/arimasgym-platform
OUT=/tmp/a9/ci_doses.txt; : > $OUT
for r in 46534592585 46550505177 46555162702 46558287893 46689072578 46770742320 46781471828 46913516117 46951553919 46997101333 47003370241 47011691499 47012752200 47015767001; do
  meta=$(gh run view $r --json headSha,conclusion,attempt,displayTitle,jobs --jq '"sha=\(.headSha) \(.conclusion) att=\(.attempt) steps_ok=\([.jobs[].steps[]|select(.conclusion=="success")]|length)/\([.jobs[].steps[]]|length)"' 2>&1)
  [ -f /tmp/a9/run_$r.log ] || gh run view $r --log > /tmp/a9/run_$r.log 2>&1
  res=$(grep -oE "RESULT: [0-9]+ assertions passed, [0-9]+ failed" /tmp/a9/run_$r.log | sort | uniq -c | tr '\n' ';' | tr -s ' ')
  req=$(grep -oE "REQUIRED-IDS checked=[0-9]+ missing=[0-9]+" /tmp/a9/run_$r.log | sort | uniq -c | tr '\n' ';' | tr -s ' ')
  t58=$(grep -oE "TEST-FILE tests/58_resource_overlap_concurrency.sh pass=[0-9]+ fail=[0-9]+" /tmp/a9/run_$r.log | sort | uniq -c | tr '\n' ';' | tr -s ' ')
  echo "$r $meta | $res | $req | $t58" | tee -a $OUT
done
```

### ro3d.sh

```bash
#!/bin/bash
# Count RO-3d outcomes per db-ci run since 1C-6 was built (from GitHub's own logs), and quote the owner's RO-3d ruling from the project log.
cd /home/claude/arimasgym-platform
: > /tmp/a9/ro3d_counts.txt
for r in 46994782946 46995954604 46997101333 47003370241 47006543417 47008699040 47011691499 47012752200 47015767001; do
  gh run view $r --log > /tmp/a9/run_$r.log 2>&1
  p=$(grep -c "PASS: RO-3d" /tmp/a9/run_$r.log); f=$(grep -c "TEST FAILED: RO-3d" /tmp/a9/run_$r.log)
  s=$(gh run view $r --json headSha,conclusion,attempt --jq '"\(.headSha[0:7]) \(.conclusion) att=\(.attempt)"')
  echo "$r $s RO-3d_pass_lines=$p RO-3d_failed_lines=$f" | tee -a /tmp/a9/ro3d_counts.txt
done
echo "=== owner ruling text in PROJECT-LOG"
grep -n "RO-3d" docs/PROJECT-LOG.md | cut -c1-420 | head -12
```

### g1.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "--- gate line 212"
sed -n 212p docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-800
echo "--- GRANT ... UPDATE in 0001-0005"
grep -n "GRANT" db/migrations/000[1-5]*.sql | grep -i "UPDATE" | cut -c1-240 | head -20
echo "--- docs mentioning app_runtime with update/grant (1A/1B)"
grep -n -i "app_runtime" docs/phase-1a/*.md docs/phase-1b/*.md | grep -i "update\|grant" | cut -c1-240 | head -15
```

### g2.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "--- migrations granting UPDATE on the 8 whole-table tables"
for t in users user_credentials sessions mfa_factors mobile_devices; do
  grep -n "ON core.$t\b" db/migrations/*.sql | grep -i "GRANT" | cut -c1-220
done
echo "--- docs naming these tables with UPDATE"
grep -n -i "user_credentials\|mfa_factors\|mobile_devices" docs/phase-1b/*.md docs/phase-1a/*.md | grep -i "grant\|update" | cut -c1-220 | head -10
echo "--- tests asserting app_runtime UPDATE limits (names)"
grep -ln "has_table_privilege\|has_column_privilege" db/tests/*.sql | head -20
```

### g3.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "--- docs on audit_log insert by runtime / forging"
grep -rn -i "audit_log\|audit log" docs/phase-1c/ACTOR-TRUST-BOUNDARY.md docs/phase-1b/ACCEPTANCE-GATE.md docs/ops/D6-HOST-VERIFICATION-PLAN.md | grep -i "insert\|forg\|runtime\|spoof\|trust" | cut -c1-330 | head -14
echo "--- ACTOR-TRUST-BOUNDARY: headings"
grep -n "^#" docs/phase-1c/ACTOR-TRUST-BOUNDARY.md | cut -c1-140
echo "--- scope statement of F-5 (which paths require a verified actor)"
grep -n -i "which\|scope\|every write\|only the" docs/phase-1c/ACTOR-TRUST-BOUNDARY.md | cut -c1-300 | head -14
```

### g4.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
ls -la db/ci | awk '{print $5, $9}'
echo "--- pg05_checks.sh outline"
grep -n "PG05-\|^# \|^usage\|PGDATABASE\|DATABASE_URL" db/ci/pg05_checks.sh | cut -c1-200 | head -50
echo "--- coverage map head"
head -30 db/ci/unmodelled-coverage.map | cut -c1-220
echo "--- counts"
wc -l db/ci/*.expected db/ci/*.map
```

### g5.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "--- 50 header"; sed -n 1,12p db/tests/50_sequence_concurrency.sh | cut -c1-260
echo "--- 51 header"; sed -n 1,14p db/tests/51_person_merge_concurrency.sh | cut -c1-260
echo "--- port usage"; grep -n "PGPORT\|ADMIN_PORT\|6432" db/tests/50_sequence_concurrency.sh db/tests/51_person_merge_concurrency.sh | cut -c1-200 | head
echo "--- test 59 / 57: tenant immutability by behaviour?"
grep -n -i "tenant_id *=\|tenant immutab\|forbid_tenant" db/tests/57_resource_core.sql db/tests/59_trainer_core.sql | cut -c1-200 | head -12
echo "--- required ids by prefix"
sed -E 's/^([A-Za-z]+).*/\1/' db/ci/required-test-ids.expected | sort | uniq -c | sort -k2 | tr '\n' ' '
```

### g6.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "--- ACCEPTANCE-GATE lines naming 1C-1 or 1C-3"
grep -n "1C-1\b\|1C-3\b" docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-520 | head -20
echo "--- PROJECT-LOG lines on accept of 1C-1 / 1C-3 / provisional"
grep -n -i "1C-1\b.*\(accept\|provisional\)\|1C-3\b.*\(accept\|provisional\)" docs/PROJECT-LOG.md | cut -c1-420 | head -14
echo "--- gate structure: headings"
grep -n "^#" docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-140 | tail -40
wc -l docs/phase-1b/ACCEPTANCE-GATE.md docs/PROJECT-LOG.md docs/ops/DEFERRED-FEATURES-REGISTER.md
```

### g7.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "=== D-16/D-17/D-18 rulings in log/gate"
grep -n "D-16\|D-17\|D-18" docs/PROJECT-LOG.md docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-380 | head -16
echo "=== 17a"
grep -n "17a" docs/PROJECT-LOG.md docs/phase-1b/ACCEPTANCE-GATE.md docs/phase-1c/RESOURCE-CORE.md | cut -c1-300 | head -8
echo "=== M-22"
grep -rn "M-22" docs --include=*.md | cut -c1-300 | head -10
echo "=== D-2"
grep -n "\bD-2\b" docs/PROJECT-LOG.md docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-300 | head -6
echo "=== TS-3j / C8-9"
grep -n "TS-3j\|C8-9" docs/phase-1c/TRAINER-CORE.md docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-300 | head -8
echo "=== D-6 plan"
head -12 docs/ops/D6-HOST-VERIFICATION-PLAN.md | cut -c1-300
```

### g8.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "=== log lines >=330 naming D-16 / D-17 / D-18 / 17a / X, Z"
awk 'NR>=330 && /D-16|D-17|D-18|17a/ {print NR": "substr($0,1,640)}' docs/PROJECT-LOG.md | head -12
echo "=== gate lines naming D-16 (1C-6 rulings)"
awk '/D-16|D-17|D-18/ {print NR": "substr($0,1,700)}' docs/phase-1b/ACCEPTANCE-GATE.md | head -8
echo "=== RESOURCE-CORE.md D-16/17/18"
grep -n "D-16\|D-17\|D-18\|17a" docs/phase-1c/RESOURCE-CORE.md | cut -c1-400 | head -10
```

### g9.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "=== M-22 table in 1C-7 prep"
grep -n "M-22[a-h]" docs/phase-1c/PHASE-1C-7-REQUIREMENTS-PREP.md | cut -c1-420 | head -14
echo "=== PG-06 and PG-07 gate headings (full)"
sed -n 73,75p docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-700
sed -n 82,84p docs/phase-1b/ACCEPTANCE-GATE.md | cut -c1-700
echo "=== OWNER-DECISION-PACK M-22 open rows"
grep -n "M-22a\|M-22e\|M-22f" docs/ops/OWNER-DECISION-PACK-1C7.md | cut -c1-420 | head -8
```

### g11.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
L=/tmp/a9/run_47011691499.log
echo "=== CI RESULT lines, run 47011691499"
grep -oE "RESULT (PG05-[0-9a-z]+|PR-[0-9]+)[^\"]*" $L | sed 's/\x1b\[[0-9;]*m//g' | sort -u | cut -c1-260
grep -oE "inventory lines: [0-9]+" $L | sort -u
echo "=== job and step names / conclusions (run 47011691499)"
gh run view 47011691499 --json jobs --jq '.jobs[]|"job=\(.name) \(.conclusion) \(.startedAt) -> \(.completedAt)"'
echo "=== permission codes referenced in tests/docs but not in catalogue"
CAT="audit.read branch.manage branch.read person.merge resource.hold.release role.approve_sensitive role.assign role.assign_sensitive role.manage role.read user.invite user.manage user.read"
grep -rhoE "'(audit|branch|person|resource|role|user|trainer|employee|file|member|booking|invoice|plan|tenant|department|position)\.[a-z_]+(\.[a-z_]+)?'" db/tests db/migrations | tr -d "'" | sort -u > /tmp/a9/out/codes_refs.txt
for c in $(cat /tmp/a9/out/codes_refs.txt); do case " $CAT " in *" $c "*) ;; *) echo "not-in-catalogue: $c";; esac; done | head -40
```

### g13.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
echo "=== failed log lines"
sed 's/\x1b\[[0-9;]*m//g' /tmp/a9/ci_47015767001_failed.log | grep -n "FAIL\|RO-3d" | cut -c1-260 | head -12
echo "=== run view"
gh run view 47015767001 --json conclusion,headSha,url --jq '{c:.conclusion,sha:.headSha,u:.url}'
echo "=== recent runs"
gh run list --limit 4 --json databaseId,headSha,conclusion,status --jq '.[]|"\(.databaseId) \(.headSha[0:7]) \(.status) \(.conclusion)"'
echo "=== repo"
git remote -v | head -1
git rev-parse HEAD
```

### g14.sh

```bash
#!/bin/bash
cd /tmp/a9/out
echo "=== 3a rows: no DELETE grant to either role AND no delete trigger (25 expected)"
awk -F'|' 'NR>=130 && NR<=181 && NF>=6 {gsub(/ /,"",$0); split($0,a,"|"); if (a[2]=="f" && a[3]=="f" && a[5]=="f") print a[1]}' chk_1_5.txt | tr '\n' ' '; echo
echo "=== of those, with ZERO 'DELETE FROM core.<t>' references in db/tests"
Z="actor_assertion_keys actor_assertion_uses domain_event_registry idempotency_keys inbox_messages outbox_messages plan_permissions sequence_counters tenant_entitlements tenants trainer_certifications trainer_specialties"
for t in $(awk -F'|' 'NR>=130 && NR<=181 && NF>=6 {gsub(/ /,"",$0); split($0,a,"|"); if (a[2]=="f" && a[3]=="f" && a[5]=="f") print a[1]}' chk_1_5.txt); do
  case " $Z " in *" $t "*) printf "%s " "$t";; esac
done; echo
echo "=== docs statements on delete for trainer_certifications / trainer_specialties"
cd /home/claude/arimasgym-platform
grep -n -i "delete" docs/phase-1c/TRAINER-CORE.md | cut -c1-300 | head -8
```

### g15.sh

```bash
#!/bin/bash
cd /tmp/a9/out
awk -F'|' 'NF>=6 && $1 !~ /relname|---|tables/ {x=$0; gsub(/ /,"",x); split(x,a,"|"); if (a[2]=="f" && a[3]=="f" && a[5]=="f" && a[4]=="f") print a[1]}' <(sed -n 128,181p chk_1_5.txt) > /tmp/a9/out/nodelete25.txt
wc -l < /tmp/a9/out/nodelete25.txt
tr '\n' ' ' < /tmp/a9/out/nodelete25.txt
echo
```

### g16.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
for f in docs/phase-1c/EMPLOYEE-CORE.md docs/phase-1c/RESOURCE-CORE.md docs/phase-1c/PERSON-RELATIONSHIP-REGISTRY.md docs/phase-1c/ACTOR-TRUST-BOUNDARY.md; do
  echo "=== $f"
  grep -n -i "no delete\|never deleted\|deletes\? \(is\|are\) \|forbid\|append-only\|DELETE" "$f" | cut -c1-240 | head -5
done
echo "=== 0006 grants (whole-table UPDATE) lines"
sed -n 155,165p db/migrations/0006_core_identity.sql | cut -c1-200
```

### g17.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform
gh run view 47003370241 --attempt 1 --json conclusion,jobs --jq '{c:.conclusion,jobs:[.jobs[]|{n:.name,c:.conclusion,failed:[.steps[]|select(.conclusion=="failure")|.name]}]}'
gh run view 47003370241 --attempt 1 --log-failed 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "RO-3[a-d]|TEST FAILED|FAILED in" | sed 's/^db\t[^\t]*\t//' | cut -c1-200 | head -12
echo "=== 47015767001 failing step name"
gh run view 47015767001 --json jobs --jq '[.jobs[].steps[]|select(.conclusion=="failure")|.name]'
```

### g18.sh

```bash
#!/bin/bash
cd /home/claude/arimasgym-platform/db/tests
echo "=== name mentions of the 27 objects in db/tests and db/ci (expect 0 by construction)"
for n in specialties_name_length_check specialties_status_check trainer_certifications_issuer_check trainer_certifications_number_check trainer_certifications_reason_check trainer_certifications_status_check trainer_profiles_name_length_check trainer_specialties_removed_check trainer_specialties_status_check outbox_pending_idx trainer_certifications_actor_idx trainer_certifications_evidence_idx trainer_profiles_photo_idx specialties_audit_detail trainer_specialties_audit_detail; do
  printf "%s=%s " "$n" "$(grep -rl "$n" . ../ci 2>/dev/null | wc -l)"
done; echo
echo "=== behavioural coverage hints in 59_trainer_core.sql / 57_resource_core.sql"
echo "tenant_id change attempts (59):  $(grep -c -i "set tenant_id\|tenant_id *=.*update\|UPDATE core.trainer_[a-z_]* SET tenant_id" 59_trainer_core.sql)"
echo "tenant_id change attempts (57):  $(grep -c -i "UPDATE core.resource[a-z_]* SET tenant_id" 57_resource_core.sql)"
echo "updated_at refs (57/59):         $(grep -c -i updated_at 57_resource_core.sql)/$(grep -c -i updated_at 59_trainer_core.sql)"
echo "old_value/new_value in audit asserts (59): $(grep -c -i "old_value\|new_value" 59_trainer_core.sql)"
echo "--- 59: assertion ids touching specialties/specialty audit"
grep -n -i "specialt" 59_trainer_core.sql | grep -i "audit\|details\|old_value\|new_value" | cut -c1-200 | head -6
echo "--- 59: check-constraint style assertions (issuer/number/reason/status/removed/name length)"
grep -n -i "issuer\|number.*refused\|reason.*refused\|name.*length\|removed" 59_trainer_core.sql | cut -c1-170 | head -12
```

## Appendix B. Raw outputs (long lines cut to 200 characters; blank "Pager usage" lines removed)

### out/chk_1_5.txt

```text
Null display is "-".
===== CHECK 1: tenant isolation (RLS ENABLE + FORCE + tenant_isolation policy)
-- 1a. counts over all 50 core tables
 tables | with_tenant_id | tid_full_rls_policy | tid_missing_something | without_tenant_id | no_tid_but_forced_rls | no_tid_no_rls 
--------+----------------+---------------------+-----------------------+-------------------+-----------------------+---------------
     50 |             41 |                  41 |                     0 |                 9 |                     1 |             8
(1 row)

-- 1b. every table WITHOUT a tenant_id (the exceptions), with RLS state
           relname            | rls | force_rls |              policies               
------------------------------+-----+-----------+-------------------------------------
 actor_assertion_keys         | f   | f         | -
 domain_event_registry        | f   | f         | -
 permissions                  | f   | f         | -
 person_relationship_registry | f   | f         | -
 plan_entitlements            | f   | f         | -
 plan_permissions             | f   | f         | -
 plans                        | f   | f         | -
 platform_counters            | f   | f         | -
 tenants                      | t   | t         | tenant_isolation,platform_admin_all
(9 rows)

-- 1c. tenant_isolation policy: roles it applies to and command, for tenant_id tables (grouped)
 cmd |    roles    | count 
-----+-------------+-------
 *   | app_runtime |    41
 r   | app_runtime |     1
(2 rows)

-- 1d. all policies that are NOT named tenant_isolation
           relname           |          polname           | polcmd 
-----------------------------+----------------------------+--------
 actor_assertion_events      | definer_insert             | a
 actor_assertion_uses        | definer_only               | *
 approval_policies           | platform_admin_all         | *
 audit_log                   | definer_insert             | a
 audit_log                   | platform_admin_all         | *
 branches                    | platform_admin_all         | *
 idempotency_keys            | platform_admin_all         | *
 inbox_messages              | platform_admin_all         | *
 outbox_messages             | platform_admin_all         | *
 outbox_messages             | relay_mark                 | w
 outbox_messages             | relay_read                 | r
 platform_invoices           | platform_admin_all         | *
 role_assignment_branches    | platform_admin_read        | r
 role_assignment_departments | platform_admin_read        | r
 role_assignments            | platform_admin_read        | r
 role_permissions            | platform_admin_all         | *
 role_permissions            | system_roles_locked_delete | d
 role_permissions            | system_roles_locked_insert | a
 roles                       | platform_admin_all         | *
 roles                       | system_roles_locked_insert | a
 roles                       | system_roles_locked_update | w
 sequence_counters           | platform_admin_all         | *
 sessions                    | platform_admin_read        | r
 tenant_entitlements         | platform_admin_all         | *
 tenant_permissions          | platform_admin_all         | *
 tenant_subscriptions        | platform_admin_all         | *
 tenants                     | platform_admin_all         | *
 users                       | platform_admin_read        | r
(28 rows)

===== CHECK 2: foreign keys between tenant tables
 fk_between_tenant_tables | composite_with_tenant_id | not_composite 
--------------------------+--------------------------+---------------
                       60 |                       60 |             0
(1 row)

-- 2b. the non-composite ones, listed
 referencing | conname | referenced | cols | refcols 
-------------+---------+------------+------+---------
(0 rows)

-- 2c. FKs from a tenant table to a NON-tenant table (reference/catalogue), count and list
           referencing            |                   conname                   |            referenced             
----------------------------------+---------------------------------------------+-----------------------------------
 core.branches                    | branches_tenant_id_fkey                     | core.tenants
 core.sequence_counters           | sequence_counters_tenant_id_fkey            | core.tenants
 core.outbox_messages             | outbox_messages_tenant_id_fkey              | core.tenants
 core.inbox_messages              | inbox_messages_tenant_id_fkey               | core.tenants
 core.idempotency_keys            | idempotency_keys_tenant_id_fkey             | core.tenants
 core.audit_log                   | audit_log_tenant_id_fkey                    | core.tenants
 core.users                       | users_tenant_id_fkey                        | core.tenants
 core.user_credentials            | user_credentials_tenant_id_fkey             | core.tenants
 core.mobile_devices              | mobile_devices_tenant_id_fkey               | core.tenants
 core.sessions                    | sessions_tenant_id_fkey                     | core.tenants
 core.refresh_tokens              | refresh_tokens_tenant_id_fkey               | core.tenants
 core.mfa_factors                 | mfa_factors_tenant_id_fkey                  | core.tenants
 core.tenant_permissions          | tenant_permissions_permission_code_fkey     | core.permissions
 core.tenant_permissions          | tenant_permissions_tenant_id_fkey           | core.tenants
 core.roles                       | roles_tenant_id_fkey                        | core.tenants
 core.role_permissions            | role_permissions_tenant_id_fkey             | core.tenants
 core.role_assignments            | role_assignments_tenant_id_fkey             | core.tenants
 core.role_assignment_branches    | role_assignment_branches_tenant_id_fkey     | core.tenants
 core.approval_policies           | approval_policies_action_permission_fkey    | core.permissions
 core.approval_policies           | approval_policies_approver_permission_fkey  | core.permissions
 core.approval_policies           | approval_policies_tenant_id_fkey            | core.tenants
 core.tenant_subscriptions        | tenant_subscriptions_plan_id_fkey           | core.plans
 core.tenant_subscriptions        | tenant_subscriptions_tenant_id_fkey         | core.tenants
 core.tenant_entitlements         | tenant_entitlements_tenant_id_fkey          | core.tenants
 core.platform_invoices           | platform_invoices_tenant_id_fkey            | core.tenants
 core.persons                     | persons_tenant_id_fkey                      | core.tenants
 core.person_merges               | person_merges_tenant_id_fkey                | core.tenants
 core.consent_records             | consent_records_tenant_id_fkey              | core.tenants
 core.person_merge_operations     | person_merge_operations_tenant_id_fkey      | core.tenants
 core.person_merge_relationships  | person_merge_relationships_registry_id_fkey | core.person_relationship_registry
 core.person_merge_relationships  | person_merge_relationships_tenant_id_fkey   | core.tenants
 core.person_unmerge_operations   | person_unmerge_operations_tenant_id_fkey    | core.tenants
 core.actor_assertion_uses        | actor_assertion_uses_tenant_id_fkey         | core.tenants
 core.actor_assertion_events      | actor_assertion_events_tenant_id_fkey       | core.tenants
 core.departments                 | departments_tenant_id_fkey                  | core.tenants
 core.positions                   | positions_tenant_id_fkey                    | core.tenants
 core.employees                   | employees_tenant_id_fkey                    | core.tenants
 core.employee_branch_assignments | employee_branch_assignments_tenant_id_fkey  | core.tenants
 core.role_assignment_departments | role_assignment_departments_tenant_id_fkey  | core.tenants
 core.file_objects                | file_objects_tenant_id_fkey                 | core.tenants
 core.resources                   | resources_tenant_id_fkey                    | core.tenants
 core.resource_holds              | resource_holds_tenant_id_fkey               | core.tenants
 core.trainer_profiles            | trainer_profiles_tenant_id_fkey             | core.tenants
 core.specialties                 | specialties_tenant_id_fkey                  | core.tenants
 core.trainer_specialties         | trainer_specialties_tenant_id_fkey          | core.tenants
 core.trainer_certifications      | trainer_certifications_tenant_id_fkey       | core.tenants
(46 rows)

===== CHECK 3: delete / append-only
-- 3a. per table: DELETE grant to app_runtime / platform_admin, and whether a trigger blocks delete (core.forbid_mutation)
           relname            | rt_delete | pa_delete | rt_trunc | delete_blocked_by_trigger | update_blocked_by_trigger 
------------------------------+-----------+-----------+----------+---------------------------+---------------------------
 role_permissions             | t         | t         | f        | f                         | f
 idempotency_keys             | t         | f         | f        | f                         | f
 approval_policies            | f         | t         | f        | f                         | f
 plan_entitlements            | f         | t         | f        | f                         | f
 plan_permissions             | f         | t         | f        | f                         | f
 platform_invoices            | f         | t         | f        | f                         | f
 tenant_entitlements          | f         | t         | f        | f                         | f
 tenant_permissions           | f         | t         | f        | f                         | f
 actor_assertion_events       | f         | f         | f        | t                         | t
 actor_assertion_keys         | f         | f         | f        | f                         | f
 actor_assertion_uses         | f         | f         | f        | f                         | f
 audit_log                    | f         | f         | f        | t                         | t
 branches                     | f         | f         | f        | f                         | f
 consent_records              | f         | f         | f        | t                         | t
 departments                  | f         | f         | f        | t                         | f
 domain_event_registry        | f         | f         | f        | f                         | f
 employee_branch_assignments  | f         | f         | f        | t                         | f
 employees                    | f         | f         | f        | t                         | f
 file_objects                 | f         | f         | f        | t                         | f
 inbox_messages               | f         | f         | f        | f                         | f
 mfa_factors                  | f         | f         | f        | f                         | f
 mobile_devices               | f         | f         | f        | f                         | f
 outbox_messages              | f         | f         | f        | f                         | f
 permissions                  | f         | f         | f        | f                         | f
 person_merge_operations      | f         | f         | f        | t                         | f
 person_merge_relationships   | f         | f         | f        | f                         | f
 person_merges                | f         | f         | f        | t                         | t
 person_relationship_registry | f         | f         | f        | f                         | f
 person_unmerge_operations    | f         | f         | f        | t                         | f
 persons                      | f         | f         | f        | f                         | f
 plans                        | f         | f         | f        | f                         | f
 platform_counters            | f         | f         | f        | f                         | f
 positions                    | f         | f         | f        | t                         | f
 refresh_tokens               | f         | f         | f        | f                         | f
 resource_holds               | f         | f         | f        | t                         | f
 resources                    | f         | f         | f        | t                         | f
 role_assignment_branches     | f         | f         | f        | f                         | f
 role_assignment_departments  | f         | f         | f        | f                         | f
 role_assignments             | f         | f         | f        | f                         | f
 roles                        | f         | f         | f        | f                         | f
 sequence_counters            | f         | f         | f        | f                         | f
 sessions                     | f         | f         | f        | f                         | f
 specialties                  | f         | f         | f        | t                         | f
 tenant_subscriptions         | f         | f         | f        | f                         | f
 tenants                      | f         | f         | f        | f                         | f
 trainer_certifications       | f         | f         | f        | t                         | f
 trainer_profiles             | f         | f         | f        | t                         | f
 trainer_specialties          | f         | f         | f        | t                         | f
 user_credentials             | f         | f         | f        | f                         | f
 users                        | f         | f         | f        | f                         | f
(50 rows)

-- 3b. summary
 tables | rt_can_delete | pa_can_delete | any_truncate | with_delete_block_trigger | no_grant_no_trigger 
--------+---------------+---------------+--------------+---------------------------+---------------------
     50 |             2 |             7 |            0 |                        17 |                  25
(1 row)

===== CHECK 4: grants of app_runtime and platform_admin
-- 4a. table-level privileges (any whole-table INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER) per role, count of tables
    rolname     | sel | ins | upd_whole_table | del | trunc | refs | trig 
----------------+-----+-----+-----------------+-----+-------+------+------
 app_relay      |   2 |   0 |               0 |   0 |     0 |    0 |    0
 app_reporting  |   0 |   0 |               0 |   0 |     0 |    0 |    0
 app_runtime    |  43 |  34 |               8 |   2 |     0 |    0 |    0
 platform_admin |  26 |  14 |               8 |   7 |     0 |    0 |    0
(4 rows)

-- 4b. app_runtime / platform_admin: tables where UPDATE is whole-table (not column-level)
    rolname     |       relname        
----------------+----------------------
 app_runtime    | branches
 app_runtime    | idempotency_keys
 app_runtime    | mfa_factors
 app_runtime    | mobile_devices
 app_runtime    | sequence_counters
 app_runtime    | sessions
 app_runtime    | user_credentials
 app_runtime    | users
 platform_admin | branches
 platform_admin | plans
 platform_admin | platform_counters
 platform_admin | platform_invoices
 platform_admin | roles
 platform_admin | sequence_counters
 platform_admin | tenant_subscriptions
 platform_admin | tenants
(16 rows)

-- 4c. column-level UPDATE: count of tables and columns per role (from has_column_privilege, excluding whole-table)
   rolname   | tables_with_col_update | cols 
-------------+------------------------+------
 app_runtime |                     18 |   85
(1 row)

-- 4d. app_runtime column-level UPDATE list per table
           relname           |                                                                                       updatable_cols                                                                     
-----------------------------+--------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 departments                 | name_ar,name_en,status,archived_at
 employee_branch_assignments | status,ended_on
 employees                   | status,terminated_on,termination_reason,primary_branch_id,department_id,position_id
 file_objects                | status,checksum_sha256,delete_reason
 person_merge_operations     | status,approved_by,approved_at,approval_fingerprint,executed_by,executed_at,merge_id,reversed_by,reversed_at,reversal_reason,reversal_blocked_reason,reversal_blocked_at,
 person_merge_relationships  | restored_at
 person_unmerge_operations   | status,approved_by,approved_at,approval_fingerprint,executed_by,executed_at,rejected_by,rejected_at,rejection_reason,invalidated_reason
 persons                     | display_name,phone_e164,email,status,merged_into
 positions                   | name_ar,name_en,status,archived_at
 refresh_tokens              | used_at
 resource_holds              | status,released_at,release_reason
 resources                   | name_ar,name_en,status,archived_at
 role_assignments            | status,decided_by,decided_at,revoked_by,revoked_at
 roles                       | name_ar,name_en,archived_at
 specialties                 | name_ar,name_en,status,archived_at
 trainer_certifications      | expires_on,evidence_file_id,status,verified_at,verified_by_actor,revoked_at,revoked_reason
 trainer_profiles            | display_name_ar,display_name_en,bio_ar,bio_en,photo_file_id,member_visible,status,archived_at
 trainer_specialties         | status,removed_at
(18 rows)

-- 4e. app_runtime: tables with NO privilege at all, and tables with INSERT
      k      |                                                                                                                                                                                          
-------------+------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 no_priv     | actor_assertion_keys,actor_assertion_uses,plan_entitlements,plan_permissions,plans,platform_counters,platform_invoices
 select_only | actor_assertion_events,approval_policies,domain_event_registry,permissions,person_relationship_registry,tenant_entitlements,tenant_permissions,tenant_subscriptions,tenants
 has_insert  | audit_log,branches,consent_records,departments,employee_branch_assignments,employees,file_objects,idempotency_keys,inbox_messages,mfa_factors,mobile_devices,outbox_messages,person_merge
(3 rows)

-- 4f. platform_admin table privileges per table (non-SELECT)
       relname        |        privs         
----------------------+----------------------
 approval_policies    | INSERT,DELETE
 audit_log            | INSERT
 branches             | INSERT,UPDATE
 plan_entitlements    | INSERT,DELETE
 plan_permissions     | INSERT,DELETE
 plans                | INSERT,UPDATE
 platform_counters    | UPDATE
 platform_invoices    | INSERT,UPDATE,DELETE
 role_permissions     | INSERT,DELETE
 roles                | INSERT,UPDATE
 sequence_counters    | INSERT,UPDATE
 tenant_entitlements  | INSERT,DELETE
 tenant_permissions   | INSERT,DELETE
 tenant_subscriptions | INSERT,UPDATE
 tenants              | INSERT,UPDATE
(15 rows)

-- 4g. function EXECUTE: functions executable by PUBLIC
 core_functions | executable_by_public | executable_by_app_runtime 
----------------+----------------------+---------------------------
             88 |                   16 |                        48
(1 row)

===== CHECK 5: SECURITY DEFINER inventory
           proname            |    owner     | secdef |             config              | public_exec |        exec_roles        
------------------------------+--------------+--------+---------------------------------+-------------+--------------------------
 assume_actor                 | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator,app_runtime
 current_actor_id             | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator,app_runtime
 person_operation_audit       | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator
 record_actor_assertion_event | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator
 verified_actor               | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator
 verify_actor_assertion       | app_migrator | t      | search_path=pg_catalog, pg_temp | f           | app_migrator
(6 rows)

-- 5b. SECURITY DEFINER anywhere outside core
 nspname | proname 
---------+---------
(0 rows)

-- 5c. SECURITY DEFINER functions lacking a pinned search_path
 proname 
---------
(0 rows)

```

### out/chk_4g.txt

```text
-- 4g-list: core functions executable by PUBLIC (name, kind, secdef, returns)
            proname             | prokind | prosecdef | returns |    owner     
--------------------------------+---------+-----------+---------+--------------
 current_tenant_id              | f       | f         | uuid    | app_migrator
 forbid_mutation                | f       | f         | trigger | app_migrator
 forbid_tenant_change           | f       | f         | trigger | app_migrator
 next_sequence                  | f       | f         | bigint  | app_migrator
 plans_immutable                | f       | f         | trigger | app_migrator
 platform_invoices_delete_guard | f       | f         | trigger | app_migrator
 platform_invoices_guard        | f       | f         | trigger | app_migrator
 role_assignment_branches_guard | f       | f         | trigger | app_migrator
 role_assignments_guard         | f       | f         | trigger | app_migrator
 role_permissions_guard         | f       | f         | trigger | app_migrator
 roles_immutable                | f       | f         | trigger | app_migrator
 set_tenant                     | f       | f         | void    | app_migrator
 tenant_subscriptions_guard     | f       | f         | trigger | app_migrator
 touch_updated_at               | f       | f         | trigger | app_migrator
 uuid_v7                        | f       | f         | uuid    | app_migrator
 validate_branch                | f       | f         | trigger | app_migrator
(16 rows)

-- 4h: functions app_runtime can execute (names)
                                                                                                                                                                                                        
--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 assume_actor,current_actor_id,employee_check_refs,entitlement_limit,file_storage_used,find_person_by_phone,has_consent,has_entitlement,has_permission,has_permission_in_department,holds_for_assignment
(1 row)

```

### out/chk_6_8.txt

```text
Null display is "-".
===== CHECK 4i: tenant_id immutability trigger on the 8 whole-table-UPDATE tables
      relname      | forbid_tenant_change 
-------------------+----------------------
 branches          | t
 idempotency_keys  | f
 mfa_factors       | t
 mobile_devices    | t
 sequence_counters | f
 sessions          | t
 user_credentials  | t
 users             | t
(8 rows)

-- 4j: tenant tables that lack a forbid_tenant_change trigger (any table with tenant_id)
          relname           
----------------------------
 actor_assertion_events
 actor_assertion_uses
 audit_log
 consent_records
 idempotency_keys
 inbox_messages
 person_merge_relationships
 person_merges
 sequence_counters
(9 rows)

===== CHECK 6: trusted actor (F-5) guard references
-- 6a. functions whose body references the actor guards
             proname              | secdef | calls_resource_require_actor | calls_verified_actor | calls_current_actor_id | calls_assume_actor 
----------------------------------+--------+------------------------------+----------------------+------------------------+--------------------
 current_actor_id                 | t      | f                            | t                    | f                      | f
 person_merge_approve             | f      | f                            | f                    | t                      | f
 person_merge_cancel              | f      | f                            | f                    | t                      | f
 person_merge_execute             | f      | f                            | f                    | t                      | f
 person_merge_operations_guard    | f      | f                            | f                    | t                      | f
 person_merge_propose             | f      | f                            | f                    | t                      | f
 person_merge_relationships_guard | f      | f                            | f                    | t                      | f
 person_operation_audit           | t      | f                            | t                    | f                      | f
 person_unmerge_approve           | f      | f                            | f                    | t                      | f
 person_unmerge_cancel            | f      | f                            | f                    | t                      | f
 person_unmerge_execute           | f      | f                            | f                    | t                      | f
 person_unmerge_operations_guard  | f      | f                            | f                    | t                      | f
 person_unmerge_propose           | f      | f                            | f                    | t                      | f
 require_person_merge_actor       | f      | f                            | f                    | t                      | f
 resource_audit_detail            | f      | f                            | f                    | t                      | f
 resource_holds_guard             | f      | t                            | f                    | t                      | f
 resource_require_actor           | f      | f                            | f                    | t                      | f
 resources_guard                  | f      | t                            | f                    | f                      | f
 specialties_guard                | f      | t                            | f                    | f                      | f
 trainer_audit_detail             | f      | f                            | f                    | t                      | f
 trainer_certifications_guard     | f      | t                            | f                    | t                      | f
 trainer_profiles_guard           | f      | t                            | f                    | f                      | f
 trainer_specialties_guard        | f      | t                            | f                    | f                      | f
(23 rows)

-- 6b. tables with app_runtime INSERT or UPDATE, and whether any trigger function on the table references an actor guard
           relname           | rt_insert | rt_update |                       trigger_fns_with_actor_guard                       
-----------------------------+-----------+-----------+--------------------------------------------------------------------------
 audit_log                   | t         | f         | -
 branches                    | t         | t         | -
 consent_records             | t         | f         | -
 idempotency_keys            | t         | t         | -
 inbox_messages              | t         | f         | -
 mfa_factors                 | t         | t         | -
 mobile_devices              | t         | t         | -
 outbox_messages             | t         | f         | -
 person_merges               | t         | f         | -
 persons                     | t         | t         | -
 refresh_tokens              | t         | t         | -
 role_assignment_branches    | t         | f         | -
 role_assignment_departments | t         | f         | -
 role_assignments            | t         | t         | -
 role_permissions            | t         | f         | -
 roles                       | t         | t         | -
 sequence_counters           | t         | t         | -
 sessions                    | t         | t         | -
 user_credentials            | t         | t         | -
 users                       | t         | t         | -
 person_merge_operations     | t         | t         | person_merge_operations_guard,person_operation_audit
 person_merge_relationships  | t         | t         | person_merge_relationships_guard
 departments                 | t         | t         | person_operation_audit
 employee_branch_assignments | t         | t         | person_operation_audit
 employees                   | t         | t         | person_operation_audit
 file_objects                | t         | t         | person_operation_audit
 positions                   | t         | t         | person_operation_audit
 person_unmerge_operations   | t         | t         | person_operation_audit,person_unmerge_operations_guard
 resource_holds              | t         | t         | person_operation_audit,resource_audit_detail,resource_holds_guard
 resources                   | t         | t         | person_operation_audit,resource_audit_detail,resources_guard
 specialties                 | t         | t         | person_operation_audit,specialties_guard,trainer_audit_detail
 trainer_certifications      | t         | t         | person_operation_audit,trainer_audit_detail,trainer_certifications_guard
 trainer_profiles            | t         | t         | person_operation_audit,trainer_audit_detail,trainer_profiles_guard
 trainer_specialties         | t         | t         | person_operation_audit,trainer_audit_detail,trainer_specialties_guard
(34 rows)

-- 6c. the guardpsql:/tmp/a9/chk_6_8.sql:27: error: unterminated quoted string

        proname         |                                                                                                                                                                 body_head     
------------------------+-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 assume_actor           |  DECLARE v_tenant uuid := core.current_tenant_id(); v_xact xid8 := pg_current_xact_id(); v_used xid8; r record; BEGIN IF v_tenant IS NULL THEN RAISE EXCEPTION 'no tenant cont
 current_actor_id       |  DECLARE v_actor uuid; BEGIN SELECT va.o_actor INTO v_actor FROM core.verified_actor() va; RETURN v_actor; END 
 resource_require_actor |  BEGIN IF current_user <> 'app_migrator' AND core.current_actor_id() IS NULL THEN RAISE EXCEPTION 'a verified actor is required to %', p_what USING ERRCODE = 'insufficient_pr
 verified_actor         |  DECLARE v_token text := nullif(current_setting('app.actor_assertion', true), ''); v_tenant uuid := core.current_tenant_id(); r record; BEGIN IF v_token IS NULL OR v_tenant I
(4 rows)

===== CHECK 7: audit coverage
-- 7a. audit_log columns
    attname     |       format_type        
----------------+--------------------------
 id             | uuid
 tenant_id      | uuid
 branch_id      | uuid
 actor_type     | text
 actor_id       | uuid
 action         | text
 resource_type  | text
 resource_id    | uuid
 details        | jsonb
 correlation_id | uuid
 occurred_at    | timestamp with time zone
(11 rows)

-- 7b. functions/triggers that INSERT INTO core.audit_log
        proname         | prosecdef |                                                                                                         attached_to                                               
------------------------+-----------+-------------------------------------------------------------------------------------------------------------------------------------------------------------------
 person_merge_approve   | f         | -
 person_merge_cancel    | f         | -
 person_merge_execute   | f         | -
 person_merge_propose   | f         | -
 person_operation_audit | t         | departments,employee_branch_assignments,employees,file_objects,person_merge_operations,person_unmerge_operations,positions,resource_holds,resources,specialties,tr
 person_unmerge_approve | f         | -
 person_unmerge_cancel  | f         | -
 person_unmerge_execute | f         | -
 person_unmerge_propose | f         | -
 resource_audit_detail  | f         | resource_holds,resources
 trainer_audit_detail   | f         | specialties,trainer_certifications,trainer_profiles,trainer_specialties
(11 rows)

-- 7c. distinct audit action strings emitted inside core function bodies (literal 2nd argument pattern)
           action           
----------------------------
 person.merge_approved
 person.merge_invalidated
 person.merge_proposed
 person.merged
 person.unmerge_approved
 person.unmerge_invalidated
 person.unmerge_proposed
 person.unmerge_rejected
 person.unmerged
 resource.create
 resource.status_change
 resource.update
 resource_hold.create
 resource_hold.release
(14 rows)

-- 7d. audit_log: privileges
    rolname     | ins | upd | del | sel 
----------------+-----+-----+-----+-----
 app_relay      | f   | f   | f   | f
 app_reporting  | f   | f   | f   | f
 app_runtime    | t   | f   | f   | t
 platform_admin | t   | f   | f   | t
(4 rows)

-- 7e. audit-writing function bodies that mention personal-text keys in the details object
        proname         | personal_keywords_in_body 
------------------------+---------------------------
 assume_actor           | {}
 person_merge_approve   | {}
 person_merge_cancel    | {}
 person_merge_execute   | {}
 person_merge_propose   | {}
 person_operation_audit | {}
 person_unmerge_approve | {}
 person_unmerge_cancel  | {}
 person_unmerge_execute | {phone}
 person_unmerge_propose | {}
 resource_audit_detail  | {}
 trainer_audit_detail   | {}
(12 rows)

-- 7f. tables whose changes are expected to be audited (mutable tenant tables) vs audit-emitting trigger count
 tables_with_audit_trigger | tenant_tables 
---------------------------+---------------
                        13 |            41
(1 row)

-- 7g. tables that have an audit trigger
           relname           |                  string_agg                  
-----------------------------+----------------------------------------------
 departments                 | person_operation_audit
 employee_branch_assignments | person_operation_audit
 employees                   | person_operation_audit
 file_objects                | person_operation_audit
 person_merge_operations     | person_operation_audit
 person_unmerge_operations   | person_operation_audit
 positions                   | person_operation_audit
 resource_holds              | person_operation_audit,resource_audit_detail
 resources                   | person_operation_audit,resource_audit_detail
 specialties                 | person_operation_audit,trainer_audit_detail
 trainer_certifications      | person_operation_audit,trainer_audit_detail
 trainer_profiles            | person_operation_audit,trainer_audit_detail
 trainer_specialties         | person_operation_audit,trainer_audit_detail
(13 rows)

===== CHECK 8: permission catalogue
          code          
------------------------
 audit.read
 branch.manage
 branch.read
 person.merge
 resource.hold.release
 role.approve_sensitive
 role.assign
 role.assign_sensitive
 role.manage
 role.read
 user.invite
 user.manage
 user.read
(13 rows)

 permission_rows 
-----------------
              13
(1 row)

-- 8b. permission codes referenced as literals in function bodies
          code          |          proname           
------------------------+----------------------------
 audit.read             | seed_system_roles
 branch.read            | seed_system_roles
 person.merge           | require_person_merge_actor
 person.merge           | seed_system_roles
 role.approve_sensitive | seed_system_roles
 role.assign            | role_assignments_guard
 role.assign            | seed_system_roles
 role.assign_sensitive  | role_assignments_guard
 role.assign_sensitive  | seed_system_roles
 role.read              | seed_system_roles
 user.invite            | seed_system_roles
 user.read              | seed_system_roles
(12 rows)

-- 8c. role_permissions / plan_permissions / tenant_permissions row counts in a fresh DB (seed)
 plan_permissions | tenant_permissions | role_permissions | roles 
------------------+--------------------+------------------+-------
                0 |                  0 |                0 |     0
(1 row)

```

### out/chk7b.txt

```text
Output format is unaligned.
##### person_operation_audit

DECLARE
  v_actor uuid;
  v_jti uuid;
  v_action text;
  v_keys text[];
  v_old jsonb;
  v_new jsonb;
  v_details jsonb;
BEGIN
  SELECT va.o_actor, va.o_jti INTO v_actor, v_jti FROM core.verified_actor() va;
  v_action := 'security.' || TG_ARGV[0] || '.' ||
              CASE WHEN TG_OP = 'INSERT' THEN coalesce(TG_ARGV[1], 'proposed') WHEN NEW.status IS DISTINCT FROM OLD.status THEN lower(NEW.status) ELSE 'updated' END;
  v_details := jsonb_build_object('sql_operation', TG_OP,
                                  'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                                  'to_status', NEW.status,
                                  'assertion_jti', v_jti);
  v_keys := CASE TG_ARGV[0]
              WHEN 'employee' THEN ARRAY['status', 'primary_branch_id', 'department_id', 'position_id']
              WHEN 'employee_branch_assignment' THEN ARRAY['status', 'ended_on']
            END;
  IF v_keys IS NOT NULL THEN
    IF TG_OP = 'INSERT' THEN
      v_old := 'null'::jsonb;
      SELECT coalesce(jsonb_object_agg(k, to_jsonb(NEW) -> k), '{}'::jsonb) INTO v_new FROM unnest(v_keys) AS k;
    ELSE
      SELECT coalesce(jsonb_object_agg(k, to_jsonb(OLD) -> k), '{}'::jsonb), coalesce(jsonb_object_agg(k, to_jsonb(NEW) -> k), '{}'::jsonb)
        INTO v_old, v_new
        FROM unnest(v_keys) AS k
       WHERE (to_jsonb(OLD) -> k) IS DISTINCT FROM (to_jsonb(NEW) -> k);
    END IF;
    v_details := v_details || jsonb_build_object('old_value', v_old, 'new_value', v_new);
  END IF;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, TG_ARGV[0], NEW.id, v_details);
  RETURN NULL;
END 
##### trainer_audit_detail

#variable_conflict use_column
DECLARE
  v_actor uuid := core.current_actor_id();
  v_label text;
  v_action text;
  v_details jsonb;
BEGIN
  v_label := CASE TG_TABLE_NAME WHEN 'trainer_profiles' THEN 'trainer_profile' WHEN 'specialties' THEN 'specialty'
                                WHEN 'trainer_specialties' THEN 'trainer_specialty' ELSE 'trainer_certification' END;
  v_action := v_label || CASE WHEN TG_OP = 'INSERT' THEN '.create' WHEN NEW.status IS DISTINCT FROM OLD.status THEN '.status_change' ELSE '.update' END;
  v_details := jsonb_build_object('from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, 'to_status', NEW.status);
  IF TG_TABLE_NAME = 'trainer_profiles' THEN
    v_details := v_details || jsonb_build_object('employee_id', NEW.employee_id, 'photo_file_id', NEW.photo_file_id, 'member_visible', NEW.member_visible);
  ELSIF TG_TABLE_NAME = 'specialties' THEN
    v_details := v_details || jsonb_build_object('code', NEW.code);
  ELSIF TG_TABLE_NAME = 'trainer_specialties' THEN
    v_details := v_details || jsonb_build_object('profile_id', NEW.profile_id, 'specialty_id', NEW.specialty_id);
  ELSE
    v_details := v_details || jsonb_build_object('profile_id', NEW.profile_id, 'evidence_file_id', NEW.evidence_file_id, 'issued_on', NEW.issued_on,
                                                 'expires_on', NEW.expires_on, 'verified_by_actor', NEW.verified_by_actor);
  END IF;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, v_label, NEW.id, v_details);
  RETURN NULL;
END 
##### resource_audit_detail

#variable_conflict use_column
DECLARE
  v_actor uuid := core.current_actor_id();
  v_branch uuid;
  v_action text;
  v_details jsonb;
BEGIN
  IF TG_TABLE_NAME = 'resources' THEN
    v_branch := NEW.branch_id;
    v_action := CASE WHEN TG_OP = 'INSERT' THEN 'resource.create' WHEN NEW.status IS DISTINCT FROM OLD.status THEN 'resource.status_change' ELSE 'resource.update' END;
    v_details := jsonb_build_object('from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, 'to_status', NEW.status,
                                    'resource_type', NEW.resource_type, 'code', NEW.code, 'parent_id', NEW.parent_id);
  ELSE
    SELECT r.branch_id INTO v_branch FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = NEW.resource_id;
    v_action := CASE WHEN TG_OP = 'INSERT' THEN 'resource_hold.create' ELSE 'resource_hold.release' END;
    v_details := jsonb_build_object('resource_id', NEW.resource_id, 'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                                    'to_status', NEW.status, 'starts_at', NEW.starts_at, 'ends_at', NEW.ends_at, 'reason', NEW.release_reason);
  END IF;
  INSERT INTO core.audit_log (tenant_id, branch_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, v_branch, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action,
            CASE WHEN TG_TABLE_NAME = 'resources' THEN 'resource' ELSE 'resource_hold' END, NEW.id, v_details);
  RETURN NULL;
END 
##### person_unmerge_execute: lines mentioning phone or audit
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
  IF s.phone_e164 IS NOT NULL AND EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = v_tenant AND p.id <> s.id AND p.status = 'ACTIVE' AND p.phone_e164 = s.phone_e164) THEN
    v_blockers := v_blockers || 'another ACTIVE person now holds the phone number of the source person'::text;
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
```

### out/chk7c.txt

```text
-- 7h: audit_log policies (roles and command)
      polname       | polcmd |     roles      |               with_check               
--------------------+--------+----------------+----------------------------------------
 definer_insert     | a      | app_migrator   | true
 platform_admin_all | *      | platform_admin | true
 tenant_isolation   | *      | app_runtime    | (tenant_id = core.current_tenant_id())
(3 rows)

-- 7i: behavioural probe in a rolled-back transaction: can app_runtime insert into audit_log directly?
BEGIN
psql:/tmp/a9/chk7c.sql:7: ERROR:  column "name" of relation "tenants" does not exist
LINE 1: INSERT INTO core.tenants (id, slug, name, status) SELECT gen...
                                            ^
ROLLBACK
-- 7j: resource_holds.release_reason and trainer/other free-text columns: check constraints
             tbl             |               conname                |                                                                                                               pg_get_constraintdef
-----------------------------+--------------------------------------+-----------------------------------------------------------------------------------------------------------------------------------
 core.sessions               | sessions_revoked_check               | CHECK (((revoked_at IS NULL) = (revoked_reason IS NULL)))
 core.sessions               | sessions_revoked_reason_check        | CHECK (((revoked_reason IS NULL) OR (revoked_reason = ANY (ARRAY['LOGOUT'::text, 'REUSE_DETECTED'::text, 'ADMIN'::text, 'PASSWORD_
 core.employees              | employees_reason_check               | CHECK ((((status = 'TERMINATED'::text) = (termination_reason IS NOT NULL)) AND ((termination_reason IS NULL) OR ((length(btrim(ter
 core.file_objects           | file_objects_deleted_check           | CHECK ((((status = 'DELETED'::text) = (deleted_at IS NOT NULL)) AND ((status = 'DELETED'::text) = (delete_reason IS NOT NULL)) AND
 core.resource_holds         | resource_holds_reason_check          | CHECK (((release_reason IS NULL) OR (release_reason ~ '^[A-Z_]{3,40}$'::text)))
 core.resource_holds         | resource_holds_release_check         | CHECK ((((status = 'RELEASED'::text) = (released_at IS NOT NULL)) AND ((status = 'RELEASED'::text) = (release_reason IS NOT NULL))
 core.trainer_certifications | trainer_certifications_reason_check  | CHECK (((revoked_reason IS NULL) OR ((length(btrim(revoked_reason)) >= 3) AND (length(btrim(revoked_reason)) <= 500))))
 core.trainer_certifications | trainer_certifications_revoked_check | CHECK ((((status = 'REVOKED'::text) = (revoked_at IS NOT NULL)) AND ((status = 'REVOKED'::text) = (revoked_reason IS NOT NULL))))
(8 rows)

```

### out/chk7d.txt

```text
-- probe: as app_runtime, insert an audit row with a forged actor_id (rolled back, scratch DB only)
BEGIN
psql:/tmp/a9/chk7d.sql:17: NOTICE:  PROBE-RESULT: app_runtime INSERT into core.audit_log with a free actor_id SUCCEEDED
DO
ROLLBACK
```

### out/chk9.txt

```text
== PG05-4 (local reproduction) inventory vs pinned list
inventory lines: 679
RESULT PG05-4(local): inventory EQUALS the pinned list
== PG05-4b (local reproduction) coverage
RESULT PG05-4b(local): objects=679 covered_by_named_test=652 uncovered=27 problems=0
== the UNCOVERED objects
check|core.specialties.specialties_name_length_check
check|core.specialties.specialties_status_check
check|core.trainer_certifications.trainer_certifications_issuer_check
check|core.trainer_certifications.trainer_certifications_number_check
check|core.trainer_certifications.trainer_certifications_reason_check
check|core.trainer_certifications.trainer_certifications_status_check
check|core.trainer_profiles.trainer_profiles_name_length_check
check|core.trainer_specialties.trainer_specialties_removed_check
check|core.trainer_specialties.trainer_specialties_status_check
sequence-or-index|core.outbox_pending_idx
sequence-or-index|core.trainer_certifications_actor_idx
sequence-or-index|core.trainer_certifications_evidence_idx
sequence-or-index|core.trainer_profiles_photo_idx
trigger|core.resource_holds.resource_holds_tenant_immutable
trigger|core.resource_holds.resource_holds_touch
trigger|core.resources.resources_tenant_immutable
trigger|core.resources.resources_touch
trigger|core.specialties.specialties_audit_detail
trigger|core.specialties.specialties_tenant_immutable
trigger|core.specialties.specialties_touch
trigger|core.trainer_certifications.trainer_certifications_tenant_immutable
trigger|core.trainer_certifications.trainer_certifications_touch
trigger|core.trainer_profiles.trainer_profiles_tenant_immutable
trigger|core.trainer_profiles.trainer_profiles_touch
trigger|core.trainer_specialties.trainer_specialties_audit_detail
trigger|core.trainer_specialties.trainer_specialties_tenant_immutable
trigger|core.trainer_specialties.trainer_specialties_touch
== PR-1 (local): SQL-authoritative objects vs pin
RESULT PR-1(local): live SQL-authoritative objects EQUAL the pinned list (36 lines)
== PR-2 (local): soft person reference candidates vs reviewed list
candidates=14
unregistered=0 stale=0
```

### out/chk10_12.txt

```text
===== CHECK 11a: migration files and numbering
23
last=23 gaps=0
0001_roles.sql 0002_core_helpers.sql 0003_core_tenant_branch.sql 0004_core_kernel.sql 0005_core_grants.sql 0006_core_identity.sql 0007_core_authorization.sql 0008_core_authorization_amendment.sql 0009
===== CHECK 11b: FK edge ordering (referenced table created in a migration <= referencing table's migration)
109
FK edges checked=109 violations=0 unmapped=0
cross-migration FK edges (referenced table from an EARLIER migration), count:
75
===== CHECK 12: concurrency tests: connection statement in each header
--- 50_sequence_concurrency.sh
--- 51_person_merge_concurrency.sh
2:# 51: person merge under concurrency (Phase 1C dose 1C-4). Real, committed transactions in separate sessions on the real roles.
--- 52_registry_runtime_privileges.sh
2:# 52: relationship-registry protection under a REAL LOGIN session (Phase 1C-4 review remediation, item 2).
4:# app_runtime (the same shape as the CI role gym_app) connects over its own connection and tries to change the registry.
5:# It connects DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer, because the pooler userlist only
9:DIRECT_PORT="${ADMIN_PORT:-$PGPORT}"
14:adm() { PGPORT="$DIRECT_PORT" psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
--- 55_scope_lock_concurrency.sh
2:# 55: real two-session concurrency tests (Phase 1C dose 1C-5b, remediation of the independent acceptance review of 1C-5).
5:# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction.
6:# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which
7:# session is blocked behind which. All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler
8:# with a server pool of 1 queues the second client instead of letting it wait on a lock, and would hide exactly what is tested here.
--- 58_resource_overlap_concurrency.sh
2:# 58: real multi-session tests for the Resource core (Phase 1C dose 1C-6, migration 0022).
3:#   RO-*  two or more sessions taking overlapping holds on one resource (and non-conflicting ones)
5:#   RR-*  two sessions releasing the same hold; a release against a status change; a reschedule that fails leaves the old hold ACTIVE
6:# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction, as a verified actor
8:# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which session is blocked.
9:# All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler with a server pool of 1 queues the second client
10:# instead of letting it wait on a lock, and would hide exactly what is tested here. So these three runs (direct, pool-1, pool-2) add NO pooled evidence.
--- 60_trainer_concurrency.sh
2:# 60: real multi-session tests for the Trainer profile core (Phase 1C dose 1C-8, migration 0023).
8:# Every session is its OWN psql process with its own PostgreSQL backend, on the real role app_runtime, in a real committed transaction, as a verified actor
10:# Timing is not guessed: a session holding an advisory lock is the barrier, and pg_stat_activity (wait_event_type = 'Lock') proves which session is blocked.
11:# All sessions connect DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer: a pooler with a server pool of 1 queues the second client
12:# instead of letting it wait on a lock, and would hide exactly what is tested here. So these three runs (direct, pool-1, pool-2) add NO pooled evidence.
13:# Assumptions (stated): READ COMMITTED isolation. Where two sessions race and either may win (TS-4, TS-5), the assertions say "exactly one commits and the final
14:# state is consistent"; they never count one specific error text across sessions (the RO-3d lesson of 1C-6).
===== run_tests.sh: how .sh tests are run through the pooled variants
3:#   ADMIN_PORT  connection used to (re)create the DB and migrate (direct to PostgreSQL)
4:#   PGPORT      connection used by the tests (set to the PgBouncer port to test under pooling)
7:export PGHOST="${PGHOST:-/tmp}" PGPORT="${PGPORT:-5433}" PGUSER="${PGUSER:-postgres}"
8:ADMIN_PORT="${ADMIN_PORT:-$PGPORT}"
13:PGPORT="$ADMIN_PORT" psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" >>"$OUT" 2>&1 || exit 1
14:PGPORT="$ADMIN_PORT" psql -v ON_ERROR_STOP=1 -qd postgres -c "CREATE DATABASE $DB" >>"$OUT" 2>&1 || exit 1
16:PGPORT="$ADMIN_PORT" ./migrate.sh >>"$OUT" 2>&1 || { echo "MIGRATION FAILED"; tail -20 "$OUT"; exit 1; }
22:echo "== tests/50_sequence_concurrency.sh" >>"$OUT"
23:bash tests/50_sequence_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in concurrency test"; tail -15 "$OUT"; exit 1; }
25:echo "== tests/51_person_merge_concurrency.sh" >>"$OUT"
26:bash tests/51_person_merge_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in person merge concurrency test"; tail -15 "$OUT"; exit 1; }
28:echo "== tests/52_registry_runtime_privileges.sh" >>"$OUT"
29:ADMIN_PORT="$ADMIN_PORT" bash tests/52_registry_runtime_privileges.sh >>"$OUT" 2>&1 || { echo "FAILED in registry runtime privilege test"; tail -15 "$OUT"; exit 1; }
31:echo "== tests/55_scope_lock_concurrency.sh" >>"$OUT"
32:ADMIN_PORT="$ADMIN_PORT" bash tests/55_scope_lock_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in scope-lock concurrency test"; tail -25 "$OUT"; exit 1; }
34:echo "== tests/58_resource_overlap_concurrency.sh" >>"$OUT"
35:ADMIN_PORT="$ADMIN_PORT" bash tests/58_resource_overlap_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in resource overlap concurrency test"; tail -25 "$OUT"; exit 1; }
37:echo "== tests/60_trainer_concurrency.sh" >>"$OUT"
38:ADMIN_PORT="$ADMIN_PORT" bash tests/60_trainer_concurrency.sh >>"$OUT" 2>&1 || { echo "FAILED in trainer concurrency test"; tail -25 "$OUT"; exit 1; }
```

### out/chk10.txt

```text
===== CHECK 10: per-test-file assertion counts (run 47011691499, commit b8154ec), first suite run (direct)
TEST-FILE tests/00_setup.sql pass=0 fail=0
TEST-FILE tests/10_isolation.sql pass=22 fail=0
TEST-FILE tests/20_roles_privileges.sql pass=17 fail=0
TEST-FILE tests/30_kernel.sql pass=29 fail=0
TEST-FILE tests/40_structure.sql pass=8 fail=0
TEST-FILE tests/45_check_constraints.sql pass=26 fail=0
TEST-FILE tests/46_platform_admin_and_remaining.sql pass=19 fail=0
TEST-FILE tests/47_identity.sql pass=80 fail=0
TEST-FILE tests/48_authorization.sql pass=144 fail=0
TEST-FILE tests/49_authorization_amendment.sql pass=8 fail=0
TEST-FILE tests/49_authorization_three_person.sql pass=13 fail=0
TEST-FILE tests/49_person_consent.sql pass=95 fail=0
TEST-FILE tests/49_person_merge.sql pass=261 fail=0
TEST-FILE tests/49_platform_subscription.sql pass=118 fail=0
TEST-FILE tests/50_sequence_concurrency.sh pass=3 fail=0
TEST-FILE tests/51_person_merge_concurrency.sh pass=22 fail=0
TEST-FILE tests/52_registry_runtime_privileges.sh pass=23 fail=0
TEST-FILE tests/53_actor_assertion.sql pass=109 fail=0
TEST-FILE tests/54_employee_core.sql pass=199 fail=0
TEST-FILE tests/55_scope_lock_concurrency.sh pass=111 fail=0
TEST-FILE tests/56_file_objects.sql pass=66 fail=0
TEST-FILE tests/57_resource_core.sql pass=97 fail=0
TEST-FILE tests/58_resource_overlap_concurrency.sh pass=90 fail=0
TEST-FILE tests/59_trainer_core.sql pass=103 fail=0
TEST-FILE tests/60_trainer_concurrency.sh pass=39 fail=0
distinct files: 25; sum of pass: 1702
--- all TEST-FILE lines identical across the three suite runs?
--- header line of each test file
00_setup.sql :: -- 00_setup.sql: test helpers + fixtures. Run as superuser in a THROWAWAY test database only.
10_isolation.sql :: -- 10_isolation.sql: tenant isolation, run on ONE session across many transactions
20_roles_privileges.sql :: -- 20_roles_privileges.sql
30_kernel.sql :: -- 30_kernel.sql: uuid v7, sequences, inbox, idempotency, audit immutability, validation
40_structure.sql :: -- 40_structure.sql: auto-iterating guard. It fails when ANY table in `core` that carries tenant data
45_check_constraints.sql :: -- 45_check_constraints.sql: every CHECK constraint in schema core is violated on purpose, and the error must name
46_platform_admin_and_remaining.sql :: -- 46_platform_admin_and_remaining.sql: objects that had no named test (gate item PG-05 criterion 4):
47_identity.sql :: -- 47_identity.sql: Phase 1C dose 1C-1 (D01 identity). Every CHECK is violated on purpose (ids CK-<constraint>, using
48_authorization.sql :: -- 48_authorization.sql: Phase 1C dose 1C-2 (D03 roles, permissions, assignments, scope, approval policy).
49_authorization_amendment.sql :: -- 49_authorization_amendment.sql: tests of migration 0008 (owner decisions 3 and 4 of 2026-12-01, applied to dose 1C-2).
49_authorization_three_person.sql :: -- 49_authorization_three_person.sql: tests of migration 0010 (owner addendum of 2026-12-01 03:54, applied to dose 1C-2).
49_person_consent.sql :: -- 49_person_consent.sql: Phase 1C dose 1C-4 (M-10 Person, merge, consent). Exit evidence of the dose: merge and uniqueness tests.
49_person_merge.sql :: -- 49_person_merge.sql: Phase 1C dose 1C-4 (owner authorisation of 2026-12-01): person.merge, the three-person merge operation,
49_platform_subscription.sql :: -- 49_platform_subscription.sql: tests of migration 0009 (D02: plans, subscription, entitlements, platform invoices), dose 1C-3.
50_sequence_concurrency.sh :: # 50: concurrent callers on ONE tenant series must get distinct, gap-free numbers.
51_person_merge_concurrency.sh :: # 51: person merge under concurrency (Phase 1C dose 1C-4). Real, committed transactions in separate sessions on the real roles.
52_registry_runtime_privileges.sh :: # 52: relationship-registry protection under a REAL LOGIN session (Phase 1C-4 review remediation, item 2).
53_actor_assertion.sql :: -- 53_actor_assertion.sql: follow-up F-5 (migration 0017), trusted actor identity and audit enforcement for the privileged person operations.
54_employee_core.sql :: -- 54_employee_core.sql: Phase 1C dose 1C-5 (owner authorisation of 2026-12-02 02:15): Employee Core and Department scope.
55_scope_lock_concurrency.sh :: # 55: real two-session concurrency tests (Phase 1C dose 1C-5b, remediation of the independent acceptance review of 1C-5).
56_file_objects.sql :: -- 56_file_objects.sql: Phase 1C dose 1C-7 (owner instruction of 2026-12-02 21:15): FileObject metadata, tenant-scoped access. Migration 0021.
57_resource_core.sql :: -- 57_resource_core.sql: Phase 1C dose 1C-6 (owner authorisation of 2026-12-03, D-6 still open): Resource core (D24). Migration 0022.
58_resource_overlap_concurrency.sh :: # 58: real multi-session tests for the Resource core (Phase 1C dose 1C-6, migration 0022).
59_trainer_core.sql :: -- 59_trainer_core.sql: Phase 1C dose 1C-8 (owner authorisation of 2026-12-03 03:10; C8-1..C8-9 adopted): Trainer profile core (D14, CAP-D14-01). Migration 0023.
60_trainer_concurrency.sh :: # 60: real multi-session tests for the Trainer profile core (Phase 1C dose 1C-8, migration 0023).
--- required ids total
303
```

### out/chk_q5.txt

```text
=== 17a: capacity column on core.resources (expect 0)
0
=== D-17: resource.hold.release in permissions and in seed_system_roles body (expect 1 and 0)
1
1
=== D-18: SECURITY DEFINER count (expect 6, no 7th) and any resource-named definer
6|0
=== D-16 A: ancestor ACTIVE rule present in resource_holds_guard / resources_guard
resource_holds_guard|t
resources_guard|t
=== owner 1C-6 authorisation entry in log
158:- **Received:** "AUTHORIZATION — BEGIN PHASE 1C-5 ONLY (EMPLOYEE CORE & DEPARTMENT SCOPE)". D-1 approved (Department scope in `role_assignments`, tenant isolation, consistency with the user's au
215:- **Owner review (19:57):** Revision 1 accepted as a clarifying document, not as final approval of the 1C-6 design or an authorisation. Guidance: no depth cap before need, `btree_gist` conditional
239:- **Owner authorisation (20:20):** documentation only, two steps: a central register per Annex 21.4 and a classification of 1C-6 items per 21.1.
247:- **Done:** `docs/phase-1c/PHASE-1C-6-CLASSIFICATION-ADDENDUM-1.md`; one-line pointers added to the classification and the register. A1 capacity column reclassified as an open decision (no Phase 1
285:- **Owner instructions:** "ابدأ 1C-7 فقط" (21:15), then by question: use **0021 for 1C-7** (1C-6 will take later numbers when authorised), and build with my M-22 recommendations as **PROVIS
=== test ids of D-16/D-17/D-18 behaviour in 57
RC-01f the five new functions are SECURITY INVOKER (the SECURITY DEFINER list of S05 is unchanged) and the guards are
RC-01h the catalogue has resource.hold.release and no system role holds it
RC-01i no capacity column (17a) and no Person, User or owner column on either table
RC-02m POSITIVE: a five-level hierarchy is accepted (no depth cap) and the chain lists every ancestor
RC-03j NEGATIVE: a middle ancestor with a descendant
RC-03o NEGATIVE (D-16 A): a hold on a leaf is refused when its middle ancestor is INACTIVE, although the leaf itself 
RC-03p POSITIVE: once every ancestor is ACTIVE again the leaf hold is accepted
RC-04 release (guarded UPDATE; permission resource.hold.release in the resource
```

### out/extras.txt

```text
=== E1 policy expression uniformity (tenant_isolation on tenant_id tables)
(tenant_id = core.current_tenant_id())|(tenant_id = core.current_tenant_id())|*|41
=== E2 SECURITY DEFINER bodies: dynamic SQL (EXECUTE) present?
assume_actor|f
current_actor_id|f
person_operation_audit|f
record_actor_assertion_event|f
verified_actor|f
verify_actor_assertion|f
=== E3 PR-1 pinned kinds
      1 exclusion-constraint
     21 optional-composite-fk
     14 partial-unique-index
=== E4 per-table DELETE refusal tests (count of 'DELETE FROM core.<t>' in db/tests)
actor_assertion_events=2 actor_assertion_keys=0 actor_assertion_uses=0 approval_policies=1 audit_log=3 branches=1 consent_records=2 departments=2 domain_event_registry=0 employee_branch_assignments=2 
=== E5 docs: verified-actor statements per dose doc
docs/phase-1c/EMPLOYEE-CORE.md:24:Common to all four: FORCE row-level security with a `tenant_isolation` policy, tenant-scoped composite foreign keys, `updated_at` touch triggers, a trigger that makes
docs/phase-1c/RESOURCE-CORE.md:15:| Functions | `resource_require_actor`, `resource_chain`, `resources_guard`, `resource_holds_guard`, `resource_audit_detail`; all SECURITY INVOKER. The S05 pin of SEC
docs/phase-1c/RESOURCE-CORE.md:22:- D-18: rows are written directly under a verified actor (F-5) with the standard audit triggers; no extra SECURITY DEFINER function.
docs/phase-1c/TRAINER-CORE.md:19:| `trainer_certifications` | a certification of a trainer (C8-4) | UNVERIFIED, VERIFIED, REVOKED; verified only by a verified actor; expiry is **derived** from `expire
docs/phase-1c/TRAINER-CORE.md:30:- Trusted actor (F-5): every write needs a verified actor (`core.resource_require_actor`; only `app_migrator` is exempt). The existing `core.person_operation_audit()` 
docs/phase-1c/TRAINER-CORE.md:34:- `db/tests/59_trainer_core.sql`: 103 assertions, ids TR-01a to TR-11h (single session, real role `app_runtime`, real trusted actor path).
docs/phase-1c/TRAINER-CORE.md:35:- `db/tests/60_trainer_concurrency.sh`: 39 assertions, ids TS-1a to TS-5d, separate psql processes, advisory-lock barriers, `pg_stat_activity` proof of who is blocked.
```

### out/nodelete25.txt (the 25 tables with no DELETE grant and no delete trigger)

```text
actor_assertion_keys
actor_assertion_uses
branches
domain_event_registry
inbox_messages
mfa_factors
mobile_devices
outbox_messages
permissions
person_merge_relationships
person_relationship_registry
persons
plans
platform_counters
refresh_tokens
role_assignment_branches
role_assignment_departments
role_assignments
roles
sequence_counters
sessions
tenant_subscriptions
tenants
user_credentials
users
```

### Remaining ad-hoc outputs quoted in the body

- `g12.sh`: `person_unmerge_execute` lines 62-63 and 87-89 (the word `phone` occurs in a blocker sentence; the audit `details` carry `blockers` text, not a phone value).
- `g17.sh`: run `47003370241` attempt 1: failed step "SQL suite THROUGH PgBouncer, server pool size 1"; RO-3a, RO-3b, RO-3c PASS; RO-3d FAILED. Run `47015767001`: failed step "SQL suite, direct connection"; same four lines.
- `g18.sh`: name-mention counts and behavioural hints for the 27 UNCOVERED objects (section 7).
