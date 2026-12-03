# Trainer profile core (Phase 1C dose 1C-8, migration 0023)

Status: **built and delivered for review, NOT accepted.** Acceptance is the owner's. Scope is CAP-D14-01 as recommended in
`PHASE-1C-8-PRE-EXECUTION-PLAN.md`; the owner approved every recommendation C8-1 to C8-9 as written.

## What it is

The trainer profile of one **employee** of the tenant: a display name, an optional bio, an optional photo link, a member-visibility flag,
the specialties the trainer is linked to, and the trainer's certifications. It is a data model with database rules. It has no API, no UI
and no booking, rating or payment logic.

## Tables (all in `core`, tenant composite keys, forced RLS for `app_runtime` only, no delete, no SECURITY DEFINER function, no extension)

| Table | Purpose | Key rules |
|---|---|---|
| `trainer_profiles` | the profile of one employee (C8-1: employee only, no `person_id`) | one profile that is not ARCHIVED per employee (partial unique index); status ACTIVE / INACTIVE / ARCHIVED; `member_visible` defaults to false (C8-9, provisional); bio at most 2000 characters; name in Arabic and/or English |
| `specialties` | the tenant's own catalogue of specialties (C8-3) | code per tenant, `^[A-Z0-9_-]{1,32}$`; ACTIVE / ARCHIVED |
| `trainer_specialties` | link profile and specialty | one ACTIVE link per pair (partial unique index); ACTIVE / REMOVED; no link to an ARCHIVED specialty or ARCHIVED profile |
| `trainer_certifications` | a certification of a trainer (C8-4) | UNVERIFIED, VERIFIED, REVOKED; verified only by a verified actor; expiry is **derived** from `expires_on`, never stored as a status; optional evidence file |

## Decisions as built

- **C8-1** employee only; the person is reached through the employee. No `person_id` column.
- **C8-2** an employee cannot become TERMINATED while a profile that is not ARCHIVED exists (trigger `employees_trainer_guard` on `core.employees`), and a profile cannot be created for a TERMINATED employee. Both orderings are race-tested (TS-1).
- **C8-3** the specialty catalogue is per tenant; a link needs an ACTIVE specialty and a profile that is not ARCHIVED (TS-2).
- **C8-4** the verifier is `core.current_actor_id()`. A caller-supplied verifier or time is overwritten by the guard, never trusted. VERIFIED is forward-only from UNVERIFIED; REVOKED is final and may be recorded even on an ARCHIVED profile.
- **C8-5** no new permission codes (the catalogue still has 13; TR-01h). Who may call these writes is decided by the application layer when it exists.
- **C8-6** the photo is an optional link to a file of kind PHOTO that is AVAILABLE at link time; certification evidence is a link to an AVAILABLE file.
- **C8-7** a trainer is not a resource. **C8-8** a trainer's branches are derived from the employee, not stored.
- Trusted actor (F-5): every write needs a verified actor (`core.resource_require_actor`; only `app_migrator` is exempt). The existing `core.person_operation_audit()` writes the audit rows (`security.trainer_profile.*`, `security.specialty.*`, `security.trainer_specialty.*`, `security.trainer_certification.*`); an invoker function adds an ordinary audit row **without personal text**. The six-function SECURITY DEFINER pin (S05) is unchanged.

## Tests

- `db/tests/59_trainer_core.sql`: 103 assertions, ids TR-01a to TR-11h (single session, real role `app_runtime`, real trusted actor path).
- `db/tests/60_trainer_concurrency.sh`: 39 assertions, ids TS-1a to TS-5d, separate psql processes, advisory-lock barriers, `pg_stat_activity` proof of who is blocked. TS-1 termination against profile (both orderings), TS-2 specialty archive against link (both orderings), TS-3 file turning DELETED against evidence link (both orderings), TS-4 two simultaneous verifications by two different verified actors (exactly one verified event, its actor is the recorded verifier), TS-5 two simultaneous profiles for one employee (exactly one commits).
- All TR and TS ids are in `db/ci/required-test-ids.expected`; a missing id fails the run.
- The PG-05 inventory (`unmodelled-objects.expected`, 76 additions, 0 removals) and the coverage map were extended; objects without a test are marked UNCOVERED in the map, not hidden.

## Stated limits

- **Direct connection only (test 60).** The three runs (direct, pool 1, pool 2) add no pooled evidence for it: a server pool of 1 would queue the second client instead of letting it wait on a lock.
- **READ COMMITTED** is assumed. The verified-actor path is the **test key** of `00_setup.sql`; the production issuer (Actor Issuer, F-5 application half) does not exist.
- **TS-3 limit:** the database sees file metadata only. A file that turns DELETED after it was linked leaves the link (TS-3j documents this). The rule enforced is "AVAILABLE at link time".
- Prisma models cover the required relations only. The three optional composite foreign keys and the two partial unique indexes are SQL-only (pinned in `prisma-diff-allowed.expected`, `sql-authoritative-constraints.expected` and `PRISMA-SQL-REPRESENTATION-GAPS.md`). `prisma` is not available in the author's workspace, so PG05-3 is decided by CI.
- C8-9 (`member_visible` default false, bio length 2000) is provisional.

## Not part of this dose, and unchanged

1C-9, NestJS P0, any API or UI, D-6, X/Z/W, PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4 and the F-5 application half stay OPEN. Person merge and unmerge are NOT production-enabled. Migrations 0001 to 0022 are untouched; 1C-6 acceptance is not affected by starting 1C-8.
