# Owner decision pack: 1C-7 and the open decisions (documentation only)

> **Owner rulings of 2026-12-03 00:17 are recorded in Part 4 (M-22b, M-22g, missing entitlement, D-16, D-17, D-18, 17a). They authorise no implementation.** Written 2026-12-02 on the owner instruction "present a concise, self-contained summary of 1C-7 ... and the exact decision options for D-6, D-16, D-17, D-18, 17a and X/Z/W". Every "recommendation" is mine and approves nothing. Nothing here authorises 1C-6, 1C-8, NestJS or any code. Sources: `docs/phase-1c/PHASE-1C-7-REQUIREMENTS-PREP.md`, `db/migrations/0021_core_file_objects.sql`, `docs/PROJECT-LOG.md`, `docs/phase-1c/PHASE-1C-6-FINAL-PREEXECUTION-PLAN.md`, `docs/phase-1c/PHASE-1C-6-CLASSIFICATION-ADDENDUM-1.md`, `docs/ops/DEFERRED-FEATURES-REGISTER.md`.

## Part 1. What 1C-7 delivered

**Built (commit 58c25cc):** migration `0021_core_file_objects.sql` (forward only; 0001 to 0020 untouched), tests `db/tests/56_file_objects.sql` (FO-01 to FO-07), the `FileObject` Prisma model, and 21 new PG-05 pins.

**What the table is:** metadata about a file, never the bytes. Kinds PHOTO and DOCUMENT. A file starts PENDING, becomes AVAILABLE only with the checksum the application verified, and can later become DELETED (soft and final). The object key is `<tenant id>/<file id>`. Name, kind, key, type and size cannot change after creation. Every change writes an audit row `security.file_object.*` with the verified actor. The platform operator has no access. The two new functions are SECURITY INVOKER (no new definer exception).

**CI evidence (author's own run, not independent):** workflow `db-ci`, run id 46951553919, https://github.com/amer7422-code/arimasgym-platform/actions/runs/46951553919, commit 58c25cc680a3766fad48b4fd252dd6091a34d808. Job `db` success, 25 of 25 steps. SQL suite 1373 assertions passed, 0 failed, in three runs (direct, PgBouncer pool 1, pool 2). PG05-1 files 21 applied 21. PG05-3 only the pinned differences. PG05-4 inventory equals the pin (564 lines). PG05-4b 563 of 564 covered; the one uncovered is `outbox_pending_idx`, unchanged. PG05 summary PASS; person review PASS; actor assertion interop PASS. The individual FO assertions are not listed in the CI log.
**Local only:** the same 1373 assertions on PostgreSQL 16.15. `prisma validate` and `migrate diff` were not run locally (no network); they ran in CI only.

**What the database cannot prove** (belongs to the application phase): that an object exists in storage, that the checksum matches the stored bytes, that a URL expires, that the declared type matches the real bytes.

**Not built:** storage provider, signed URLs, link tables to owners (member photo, employee document), any `file.*` permission code.

### M-22: the provisional values as built (not confirmed by you)

| Id | Question | Value as built | Your action |
|---|---|---|---|
| M-22a | Storage provider | None chosen. Your 2026-12-01 instruction was "S3-compatible". | Confirm, or name a provider and region constraints |
| M-22b | Limits and types | PHOTO up to 5,242,880 bytes (5 MiB), jpeg, png, webp. DOCUMENT up to 10,485,760 bytes (10 MiB), pdf. **Check:** you wrote "5 MB / 10 MB"; I built MiB (binary). If you meant 5,000,000 and 10,000,000 bytes, a new forward migration is needed. | Confirm MiB or ask for MB |
| M-22c | Kinds | PHOTO, DOCUMENT. Clinical attachments excluded until the 1E clinical boundary. | Confirm or add kinds |
| M-22d | Links to owners | No link tables in 1C-7; each consuming domain will own its link row. No polymorphic owner column. | Approve or choose polymorphic |
| M-22e | Lifecycle | PENDING, AVAILABLE, DELETED (soft, final). No hard delete of metadata. No retention period or legal hold. | Confirm states; set retention and legal-hold policy later |
| M-22f | Signed URL life | Not in the database. A policy value for the application. | Leave to the application phase, or name a range |
| M-22g | Quota | Entitlement key `files.storage_bytes` caps the bytes of non-DELETED files, enforced under a per-tenant lock. No entitlement means no cap. **Over quota blocks the insert.** | Confirm blocking, or ask for warning only |
| M-22h | Who may read | Tenant scope only, through RLS. No new permission code. Reading by owning record is for the application. | Decide whether a dedicated `file.*` code exists |

**To accept 1C-7** you say one of: accept as built (with M-22 values confirmed or still provisional), or accept with the changes you list. Acceptance would not close any other item.

## Part 2. The open decisions and their exact options

All six block only 1C-6 (the resource core) or the later release of holds. None blocks the application plan.

### D-16: what a parent resource is
A resource (room, court, trainer slot, equipment) may have a parent. No document defines what a parent means.

| Option | Rule for a hold on resource R | New column | Risk |
|---|---|---|---|
| **A** every parent is operational | R **and every ancestor** must be ACTIVE | none | A deactivated grouping also blocks its courts (restrictive, easy to see) |
| **B** every parent is organisational | only R must be ACTIVE | none | A lane can be held while its pool is closed; caught only by D13 in 1E, silently until then |
| **C** explicit attribute per resource | a new column decides which parents gate children | yes, with checks and tests | Scope grows; needs a documented requirement that does not exist |

My recommendation: **A**. Restricting first is safe to loosen later (a flag); loosening first cannot be tightened without auditing holds already taken. Needed before 0021 of 1C-6.

### D-6: the production PostgreSQL host and `btree_gist`
The resource core needs the extension `btree_gist` (to stop overlapping holds). Options: (1) a VPS you control (you install and verify it); (2) a managed service (you name which one). **What I need:** the host, region and PostgreSQL version. **Evidence so far:** on one Aiven free-plan service (PostgreSQL 18.7) the extension installed with the provider admin user and the planned overlap constraint behaved as expected; GRANT, SECURITY DEFINER and PgBouncer were not tested. This does not prove your production host. D-6 closes only when the permission is verified on the host you name.

### D-17: one release permission code
Option **yes**: add exactly one permission code `resource.hold.release`, assigned to no system role; tenants assign it through role administration. The release function is uncallable until a role holds it. Option **no**: the function checks tenant and verified actor only, and the branch-permission gap is stated as open. My recommendation: yes.

### D-18: how a hold is created
Option **yes**: creation is a direct insert by a verified actor with an ordinary audit event, no second definer function. Named risk: a runtime session of the tenant can claim slots (denial of a slot; it cannot release someone else's hold). Option **no**: a second definer function is added (one more security exception to review). My recommendation: yes; D13 wraps creation in 1E.

### 17a: a capacity column on resources
Option **include** the column in 0021. Option **defer**, adding it later by an additive migration. No Phase 1A document requires it; capacity enforcement is D13 in 1E. My recommendation: defer. Until you decide, the capacity line in the plan is not adopted.

### X / Z / W: how release is enforced between D13 and D24
Needed before release is enabled in a real environment (1E), not before 0021.

| Option | What it does | Cost |
|---|---|---|
| **X** | A D13 definer wrapper becomes the only caller of the D24 release function; the application role loses direct execute. | An eighth definer exception, needs your approval |
| **Z** | An opaque owner reference on the hold, checked by the release function. | Reopens an earlier decision that D24 holds no owner |
| **W** | Accept the application-level check only. | **Not equivalent to X or Z.** Anything that runs as the application role can call release directly and bypass D13's check. You must record the risk in writing and document access limits enforced outside the database (it has one runtime role); none exists or is planned. If they cannot be enforced, release stays disabled under W. |

My recommendation: **X**. Tests T1 to T3 (direct call refused, D13 path only, no cross-tenant or cross-branch release) belong to 1E.

## Part 3. What you can answer in one message

1. 1C-7: accept as built, or accept with changes. M-22a to M-22h: confirm, change, or "keep provisional".
2. D-16: A, B or C.
3. D-6: host, region, PostgreSQL version (or "not yet").
4. D-17: yes or no. D-18: yes or no. 17a: include or defer. X/Z/W: X, Z or W, or "decide in 1E".
5. A separate explicit authorisation to write 1C-6 after items 2 to 4 are settled. I will not start it on these answers alone.

Open and unchanged: PG-06, PG-07, R-02, R-04, R-05, F-4, F-5 (application half); independent review of 1C-5b not evidenced; person merge and unmerge not production-enabled.

## Part 4. Owner rulings recorded (2026-12-03 00:17, Africa/Cairo)

Source: the owner message headed "OWNER RULINGS - INITIAL DECISIONS (NO IMPLEMENTATION AUTHORIZATION)". The rulings below are the owner's, recorded as written. Parts 1 to 3 above are kept as they were when written; where a table row there says "not confirmed" or "open", this Part supersedes it for the items listed here.

| Item | Owner ruling | Effect on built work |
|---|---|---|
| M-22b limits | Keep the existing MiB limits: 5 MiB (5,242,880 bytes) for supported images, 10 MiB (10,485,760 bytes) for PDF. No migration authorised. | None. Matches 0021 as built. |
| M-22g quota | Keep the implemented hard rejection when the normal storage quota is exceeded. Do not replace it with warning-only behaviour. | None. Matches 0021 as built (over quota raises an exception). |
| Missing entitlement | Preserve the implemented 1C-7 behaviour for now (no `files.storage_bytes` entitlement means no cap). The owner states this is **not** approval of unlimited storage as a permanent SaaS policy. | None now. Before any future change, three things must be defined: entitlement provisioning, package quotas, and the missing-entitlement policy. |
| D-16 | Option A: every ancestor must be ACTIVE for a hold on a child resource to be allowed. | Applies to 1C-6 when authorised. Not built. |
| D-17 | Yes: add the dedicated permission `resource.hold.release`, assigned to no default system role. | Applies to 1C-6 when authorised. Not built. |
| D-18 | Direct insertion under a verified trusted actor identity with the standard audit triggers. No additional SECURITY DEFINER function. | Applies to 1C-6 when authorised. Not built. |
| 17a | Defer the resource capacity column to D13 in 1E, through a later forward-only migration if required. | The capacity line is not in 0021 of 1C-6. |

**Not an implementation authorisation.** The owner states these are decisions, not authorisation to implement.
- Migration 0021 and every existing migration stay unmodified; no corrective migration; FO-05 tests unchanged.
- 1C-7 stays accepted as built (acceptance of 2026-12-02 23:56 unchanged).
- 1C-6, 1C-8, 1C-9 and NestJS P0 are not started and not authorised.

**Still open, as the owner directed:**
- D-6 (production host, region, PostgreSQL version; `btree_gist` verified on that host).
- X / Z / W (release enforcement between D13 and D24).
- M-22a (storage provider), M-22c (kinds), M-22d (links to owners), M-22e (lifecycle, retention, legal hold), M-22f (signed URL life), M-22h (who may read, `file.*` code).

**Follow-on definition owed by the owner before the missing-entitlement policy can change (open, no date):** entitlement provisioning for new tenants, package quotas per plan, and what a tenant without an entitlement row may do. Plan sizes are UNKNOWN in the repository today.

**What these rulings do not say (not inferred):** whether 1C-6 may start once D-6 is closed, or in what order; that needs a separate explicit authorisation, as in Part 3 item 5.
