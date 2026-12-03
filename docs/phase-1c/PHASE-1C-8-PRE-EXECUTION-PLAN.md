# Phase 1C-8 Pre-Execution Plan: D14 Trainer profile core (CAP-D14-01)

> **PLAN ONLY, for owner review. NO IMPLEMENTATION AUTHORISED.** Written 2026-12-03 on the owner's authorisation "PHASE 1C-8 PRE-EXECUTION PLAN ONLY". No migration, SQL, test, Prisma schema or application code exists or is authorised. Everything below is a **proposal by the implementing agent, not a decision**, and nothing has been reviewed by anyone independent. Evidence classes: (F) read from a repository file; (N) not verified.
> **Not changed by this document:** D-6, X/Z/W, PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 application half stay OPEN. Person merge/unmerge stays NOT PRODUCTION-ENABLED. 1C-9 and NestJS P0 are not started.

## 0. Naming check against the repository

The repository calls this dose **"D14 Trainer profile core"** (F: `docs/phase-1a/H-phase-1b-1f-execution-plan.md` row 1C-8, exit evidence "Tests"). The capability is **CAP-D14-01 "Trainer profile, certifications, specialties", phase 1C (core)** (F: `A-capability-matrix.md`). The glossary defines **Trainer = "An Employee (or contractor) with trainer profile", "coach" in UI only** (F: `C-glossary.md`). "Practitioner" (dietitian, clinic staff) belongs to D16/D17 and is **not** part of 1C-8; this plan uses "trainer" and the owner can rename.

## 1. Scope

**In 1C-8 (CAP-D14-01 only):** the trainer profile of an employee, the tenant's specialty catalogue and the link of specialties to trainers, and the trainer's certifications (with optional evidence file).

**Not in 1C-8 (stays with 1E-5 or later, F: capability matrix):** availability and schedules (CAP-D14-02), client assignment and trainer-member relationships (-03), commission rules and statements (-04, a financial domain), substitute and cover handling (-05), PT sessions and class links (D13), any trainer calendar or `core.resources` row for a trainer slot, any health or clinical field (D17 boundary), login of the trainer (User to Person link is still deferred: D-2 of 1C-5).

## 2. How a trainer relates to the existing model (F: 0018, 0019, 0021, 0022)

| Existing object | Relation in 1C-8 |
|---|---|
| `core.employees` (0018) | **A trainer profile belongs to exactly one employee** (`(tenant_id, employee_id)` composite FK). This is the only route to a Person: the profile has **no `person_id`** (see C8-1). One live profile per employee. |
| `core.persons` | Reached only through the employee. Because `core.employees.person_id` is `MERGE_BLOCKING` (D-4, binding 1C-5b ruling: any employee record, even TERMINATED, blocks merge/unmerge), a Person who has a trainer profile is **already protected** from automatic merge. |
| `core.branches` | **Derived**, not stored: a trainer works where the employee has live `employee_branch_assignments` (and `primary_branch_id`). No duplicate branch table (C8-8). |
| `core.departments` / `positions` | Derived from the employee (`department_id`, `position_id`). Not duplicated. |
| `core.resources` (0022) | **No link.** A trainer is not a resource row in 1C-8 (C8-7); the resource vocabulary (ROOM, ZONE, COURT, POOL, OTHER) is unchanged. Trainer time is D13/1E-5. |
| `core.file_objects` (0021) | Optional links: profile photo (kind PHOTO) and certification evidence (kind DOCUMENT). Per the 1C-7 ruling M-22d the consuming domain owns the link; so the link columns live here. |
| Contractors / freelancers | Modelled as an employee record (position e.g. a contractor title) until a contractor domain is decided. **Stated limit**, see C8-1. |

## 3. Planned tables (one forward-only migration, `0023_core_trainer_core.sql`)

All tables: `id uuid` v7 primary key, `tenant_id` with composite foreign keys, `created_at`, `updated_at` with the existing touch trigger, `tenant_id` immutable trigger, FORCE RLS with the `tenant_isolation` policy for `app_runtime` only (**no `platform_admin` policy**, the tables hold personal data, as 0018/0022/0021), no DELETE and no TRUNCATE for the runtime (a no-delete trigger as in 0022), soft states only.

1. **`core.trainer_profiles`**: `employee_id` (immutable), `display_name_ar`, `display_name_en` (at least one, trimmed length checks), `bio_ar`, `bio_en` (optional, provisional limit 2000 characters), `photo_file_id` (optional, link to a PHOTO file object), `member_visible boolean NOT NULL DEFAULT false` (a stored flag only; who may see what is the application's duty), `status` `ACTIVE | INACTIVE | ARCHIVED`, `archived_at` (set exactly when ARCHIVED, same CHECK style as 0022). Partial unique index: one non-ARCHIVED profile per `(tenant_id, employee_id)`.
2. **`core.specialties`** (tenant catalogue): `code` (unique per tenant, format check), `name_ar`, `name_en`, `status ACTIVE | ARCHIVED`. No platform seed (C8-3).
3. **`core.trainer_specialties`** (link): `(tenant_id, profile_id, specialty_id)`, unique per pair, `status ACTIVE | REMOVED` (soft; never deleted), `removed_at`.
4. **`core.trainer_certifications`**: `profile_id` (immutable), `title`, `issuer`, optional `certificate_no`, `issued_on`, optional `expires_on` (CHECK not before `issued_on`), optional `evidence_file_id` (DOCUMENT file object), `verification` `UNVERIFIED | VERIFIED | REVOKED` (one-way: UNVERIFIED to VERIFIED to REVOKED, or UNVERIFIED to REVOKED), `verified_at`, `verified_by_actor` (the verified actor, from `core.current_actor_id()`, never a caller argument), `revoked_reason` when REVOKED. **Expiry is derived by queries; no stored status changes with time** (no job exists).

No capacity, price, rate, salary, commission or medical column anywhere.

## 4. Status lifecycles, constraints and guards

- **Profile:** ACTIVE and INACTIVE switch both ways; ARCHIVED is final (no reactivation, archive and create a new profile). Creation and activation require the employee to exist in the tenant and **not be TERMINATED** (ON_LEAVE is allowed). Display names, bio and photo are editable while not ARCHIVED; `employee_id` is immutable (no column privilege).
- **Employee termination (C8-2):** the guard on `core.employees` cannot be edited (0018 stays untouched), so 0023 adds a **separate BEFORE UPDATE trigger on `core.employees`** that refuses moving an employee to TERMINATED while a non-ARCHIVED profile exists, with a clear message. Lock order (fixed, the D-16 lesson): employee row, then profile, then certifications and specialty links, then file objects and specialties, never the reverse. Profile creation and activation lock the employee row `FOR SHARE` and re-check its status after the lock.
- **Specialties:** a link needs an ACTIVE specialty and a non-ARCHIVED profile (both locked `FOR SHARE`, re-checked). Archiving a specialty is allowed while links exist (history), but no new link can be created.
- **Certifications:** insert needs a non-ARCHIVED profile; the evidence file must exist in the tenant, be kind DOCUMENT and state AVAILABLE **at link time** (locked `FOR SHARE`). A file that later becomes DELETED leaves the link in place (stated limit: the database cannot see the object store). Verification fields can only be set together, only by moving forward, and `verified_by_actor` is filled by the database from the verified actor.
- **F-5 (D-15 pattern, 0022):** every write needs a verified actor and fails closed when `core.current_actor_id()` is null; only `app_migrator` is exempt. Audit by the existing `core.person_operation_audit()` as AFTER triggers with labels `trainer_profile`, `specialty`, `trainer_specialty`, `trainer_certification` (writes `security.<label>.created/updated/...` rows naming the actor, with old and new values); **the function is not replaced again.** `app_runtime` cannot forge `security.*` rows (unchanged, 0017).
- **Grants:** `app_runtime` SELECT and INSERT; column-level UPDATE only on mutable columns (profile: names, bio, photo, `member_visible`, status, `archived_at`; specialty: names, status; link: status, `removed_at`; certification: `expires_on`, `evidence_file_id`, verification columns). No UPDATE on tenant, employee, profile or code columns.
- **No new SECURITY DEFINER function** (the S05 pin stays at six), **no new extension**, no `btree_gist` use: 1C-8 adds no dependency on the target host beyond what 1C-5 already used, so D-6 is neither advanced nor blocked by it.

## 5. `person_relationship_registry` classification

- **No table of 1C-8 has a `person_id` column** (every reference to a Person goes through `core.employees`), so **no new registry row and no new soft-reference line** are expected; PR-2 must keep passing unchanged, and every uuid column must have a foreign key (`verified_by_actor` is a user id with a foreign key to `core.users`, or is declared and explained as an audit reference; the plan prefers the foreign key).
- Interaction with D-4: unchanged. A Person with an employee (hence possibly a trainer profile) cannot be merged or unmerged automatically. A new test proves that a Person whose employee has a trainer profile still appears in `core.person_merge_blockers`.
- **If the owner chooses C8-1 option B** (profile attached to a Person with an optional employee, to cover contractors), a `core.trainer_profiles.person_id` column appears and must be registered **`MERGE_BLOCKING`** (consistent with D-4: no handler is authorised), with the handling note and tests; this enlarges the dose and the merge blockers function must be re-verified.

## 6. Migration, tests, Prisma and PG-05

- **Migration:** exactly one, `0023_core_trainer_core.sql` (next free number, confirmed again at authorisation); 0001 to 0022 byte-identical (`git diff --name-status`).
- **SQL tests:** `db/tests/59_trainer_core.sql` (ids `TR-*`): structure and constraints stand alone with guards off, tenant isolation both directions, cross-tenant FK refusals (employee, file object, specialty), lifecycle one-way rules, verified-actor fail-closed (and `app_migrator` exemption), audit rows with actor and old/new values, grants (no delete, no truncate, column UPDATE limits), no definer function, no new permission code, the D-4 merge-blocker proof, no `platform_admin` access, exactly one new migration.
- **Concurrency tests (real separate sessions, direct connection, advisory-lock barriers and `pg_stat_activity` proof, as 55 and 58):** `db/tests/60_trainer_concurrency.sh` (ids `TS-*`): profile creation or activation against employee termination, **both orderings**; two simultaneous profiles for one employee (one commits); certification evidence link against the file turning DELETED, both orderings; specialty archive against a new link, both orderings; two verifications of one certification (one wins). Assertions state "exactly one commits and the final state is consistent" and do **not** count one specific error text across sessions (lesson of the RO-3d observation, which stays under watch and is not modified).
- **Required ids and map:** every new id in `db/ci/required-test-ids.expected`; new triggers mapped in `db/ci/unmodelled-coverage.map` (touch and `tenant_immutable` triggers may stay UNCOVERED as in 1C-6, stated).
- **Prisma:** models `TrainerProfile`, `Specialty`, `TrainerSpecialty`, `TrainerCertification`. Partial unique indexes, CHECKs, guards and RLS are SQL-authoritative; the PG-05 inventory (`unmodelled-objects.expected`), the Prisma diff pin (`prisma-diff-allowed.expected`) and the PR-1 pins are extended only for lines that were read and explained. **`prisma validate` and `migrate diff` cannot run in the authoring workspace; they are decided by CI** and the plan assumes up to one round of pin correction, as in 1C-6.
- **Counts are not predicted as results.** Rough size only: about 80 single-session and about 30 concurrency assertions; the real numbers are counted after the run.
- **CI evidence required before any acceptance claim:** run id, URL, commit SHA, job results, `TEST-FILE` pass/fail per test, REQUIRED-IDS, PG-05 and PR-1 results, direct, pool 1 and pool 2 reported separately; any failed attempt reported as such. Test 60 uses the direct connection, so it adds no pooled evidence.

## 6a. Invariants

1. A profile exists only for a non-TERMINATED employee of the same tenant; a TERMINATED employee cannot keep a non-ARCHIVED profile (both orderings under concurrency).
2. At most one non-ARCHIVED profile per employee.
3. Links, certifications and file references never cross tenants (composite FKs plus guards).
4. No hard delete; no time-driven status; no value derived from the caller's claim of identity.
5. A certification's verification moves forward only and records the verified actor.

## 7. Decisions needed before any code (proposals marked, owner to rule)

| # | Decision | Recommendation | Alternative |
|---|---|---|---|
| **C8-1** | Subject of a profile | **A: employee only** (no `person_id`; contractors are employee records for now) | B: Person plus optional employee, to model true contractors; adds a Person reference (`MERGE_BLOCKING`) and size |
| **C8-2** | Employee termination while a profile is live | **Refuse** with a clear message (no cascade, as D-16) | Auto-set INACTIVE; or allow and let the application reconcile |
| **C8-3** | Specialties | **Tenant catalogue plus link table**, bilingual, archivable, no platform seed | Free-text list per trainer; a platform-fixed list |
| **C8-4** | Certification scope | Title, issuer, optional number, dates, optional evidence file, three-state verification with verified actor; expiry derived | Add a verification workflow with separate approver; or no verification state |
| **C8-5** | Permission codes | **None new** (precedent 1C-5 and 1C-7: the application authorises, the database requires a verified actor); stated limit: any verified actor can write | New codes such as `trainer.manage` and `trainer.certification.verify`, enforced in the database like `resource.hold.release` |
| **C8-6** | Profile photo | Optional link to a PHOTO file object (valid, same tenant, AVAILABLE at link time) | Defer the photo to a later dose |
| **C8-7** | Trainer as a bookable resource | **No** in 1C-8 (no new resource type); decided with D13/1E-5 | Add a trainer resource type now (changes the 0022 CHECK vocabulary through a new migration) |
| **C8-8** | Branch of a trainer | **Derived** from the employee's assignments, no table | A dedicated trainer-branch table |
| **C8-9** | Member visibility and text limits | Stored `member_visible` flag defaulting to false; bio limit 2000 characters (provisional, a change needs a new migration) | No flag in 1C-8; different limits |

Open dependencies that this plan does not resolve (F: earlier rulings): **D-2** (User to Person link deferred) means a trainer cannot yet be tied to a login for the coach app; this must be revisited before the application phase, not inside 1C-8. **F-5 application half / Actor Issuer** still blocks production activation of every employee, resource and trainer operation. **D-6** still requires host verification of the extension and definer rules; 1C-8 itself adds none.

## 8. Risks and stated limits

- Trainer-as-employee hides true contractors until C8-1 option B or a contractor domain exists.
- Any verified actor can edit trainer data until permissions (C8-5) or the application layer restrict it; certificate numbers are personal data and appear in audit `old_value` and `new_value` (same behaviour as other audited tables).
- The database cannot confirm that an evidence file exists in the store or that a certificate is genuine; the verification state records a claim by an actor, nothing more.
- A new BEFORE UPDATE trigger on `core.employees` touches a table of an accepted dose; the plan limits it to one refusing guard with its own tests and leaves the 0018 guards untouched. If the owner prefers no change to `core.employees`, the alternative is to enforce the rule on the profile side only (profile activation checks the employee) and let the application block termination: weaker, stated.
- The RO-3d concurrency observation (1C-6) stays under watch; 1C-8 concurrency tests are written to avoid the same fragility.

## 9. Acceptance criteria

1. One new migration; 0001 to 0022 byte-identical; no new SECURITY DEFINER function; no new extension; no change to `person_operation_audit()`.
2. All invariants of 6a hold under every tested ordering with real sessions.
3. PG-05 inventory equals the pinned list; Prisma diff shows only explained lines; PR-1 and PR-2 pass with no new registry row (or each new line explained under C8-1 B).
4. SQL suite passes direct, pool 1 and pool 2 with counted results; required ids all present.
5. Documents updated in the same dose: `ACCEPTANCE-GATE.md`, a `TRAINER-CORE.md` (what was built and deviations), `PROJECT-LOG.md`. Owner acceptance is the owner's; D-6 and all other gates stay as ruled.

Stop here: nothing proceeds without the owner's rulings on C8-1 to C8-9 and an explicit authorisation to build 1C-8.
