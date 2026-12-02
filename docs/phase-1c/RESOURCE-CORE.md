# Resource core and holds (Phase 1C, dose 1C-6, migration 0022)

Status: BUILT, NOT ACCEPTED. Local run and CI evidence are recorded in `docs/PROJECT-LOG.md`; nothing here is independent evidence and
nothing closes without the owner's acceptance. D-6 (host verification) stays OPEN. This dose is verified locally and in CI only; it is not
applied to production.

## What exists

| Object | Purpose |
|---|---|
| `core.resources` | A bookable resource of exactly one branch (ROOM, ZONE, COURT, POOL, OTHER), in a tree by `parent_id`. Status ACTIVE / INACTIVE / ARCHIVED. Code unique per (tenant, branch). No capacity column (ruling 17a: deferred to D13 in 1E). |
| `core.resource_holds` | A half-open time range `[starts_at, ends_at)` held on one resource. Status ACTIVE / RELEASED. |
| `resource_holds_no_overlap` | `EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'ACTIVE')`. Needs `btree_gist` (installed by the migration in schema `public`; it installed as the non-superuser `app_migrator` locally). |
| Permission `resource.hold.release` | In the catalogue, assigned to no default system role (ruling D-17). |
| Functions | `resource_require_actor`, `resource_chain`, `resources_guard`, `resource_holds_guard`, `resource_audit_detail`; all SECURITY INVOKER. The S05 pin of SECURITY DEFINER functions stays at six. |

## Owner rulings applied (2026-12-03 00:17)

- D-16 option A: a hold needs the resource and every ancestor to be ACTIVE; deactivating or archiving a resource is refused while it or
  any descendant has a future ACTIVE hold.
- D-17: `resource.hold.release` exists and is held by no default system role (the owner role is explicitly excluded from receiving it).
- D-18: rows are written directly under a verified actor (F-5) with the standard audit triggers; no extra SECURITY DEFINER function.
- 17a: no capacity column.
- 1C-7 and migration 0021 and the FO-05 tests are untouched.

## Concurrency protocol (what the guards do)

- A hold insert takes `FOR SHARE` on the resource and on every ancestor (ordered by id) and re-checks that each is ACTIVE.
- A status change relies on the UPDATE's own row lock and then checks for future ACTIVE holds on the resource or any descendant.
- A release is a guarded UPDATE: it locks the hold row, then share-locks the resource. A status change never takes hold locks, so there is
  no lock cycle.
- Overlap between two holds of the same resource is decided by the exclusion constraint itself, so a second session waits for the first one's
  commit or rollback and then fails with 23P01 (or succeeds after a rollback).

## Deviations from the pre-execution plan (flagged for the owner)

1. **No definer function for release (D-14).** Release is a guarded UPDATE with a column privilege (`status`, `released_at`, `release_reason`) and a
   trigger that checks `resource.hold.release` in the resource's branch. Consequence: the SECURITY DEFINER pin (S05) did not change.
2. **Permission code format relaxed.** `permissions_code_check` now allows one or two dots (`^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){1,2}$`), because
   `resource.hold.release` has three segments. The PG-05 pin of that constraint was updated; RC-01k and RC-01l test that malformed codes and
   four-segment codes are still refused.
3. **Audit action name** is `security.resource_hold.released` (the plan wrote `.release`), because the generic audit function derives it from the status.
4. **`parent_id` is immutable** (no column privilege), so there are no re-parent or cycle tests. The plan's section 3 wins over sections 6 and 9.
5. **No `platform_admin` policy** on either table, following 0018.
6. **Two new SQL-only object kinds are pinned:** `exclusion` in the PG-05 inventory and `exclusion-constraint` in the SQL-authoritative list, because
   Prisma has no representation of EXCLUDE constraints.

## Known limits (not claimed)

- Holds on a parent and on its descendant for the same slot are independent (RC-03i documents it). Cross-level conflict is D13's, in 1E.
- The concurrency test (58) uses direct connections to PostgreSQL by design (a pool of size 1 would queue sessions instead of letting them wait on
  locks), so its runs under the PgBouncer jobs add **no pooled evidence**. READ COMMITTED is assumed.
- The verified-actor path is the database path with the test key; the production issuer does not exist yet (F-5 application half is open).
- The `touch` and `tenant_immutable` triggers of both tables have no named test (marked UNCOVERED in the PG-05 coverage map).
- Prisma models were added without the Prisma CLI being available locally; `prisma validate`, `prisma migrate diff` and the extension of
  `prisma-diff-allowed.expected` are decided by the first CI run, not assumed.
- Still open and not authorised: D-6, X/Z/W, M-22 a, c, d, e, f, h, the entitlement policy, 1C-8, 1C-9, NestJS P0.

## Tests

- `db/tests/57_resource_core.sql`: 83 assertions RC-01..RC-07 (single session; RC-06g/h are the induced audit failure, RR-9).
- `db/tests/58_resource_overlap_concurrency.sh`: 74 assertions RO / RS / RR (separate psql processes, advisory-lock barriers, `pg_stat_activity`
  proof that the second session is blocked).
- `db/ci/required-test-ids.expected`: every id above must appear as a PASS line; `db/run_tests.sh` fails the run if one is missing.
