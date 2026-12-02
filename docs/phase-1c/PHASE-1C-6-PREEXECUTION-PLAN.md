# Phase 1C-6 Pre-Execution Plan: D24 Resource core (CC-02 / CC-03)

> **Status 2026-12-02: PLAN ONLY. Nothing in this document is built.** No migration, table, test or code for 1C-6 exists. Implementation waits for the owner's rulings on D-1 to D-9 and a separate explicit authorisation. Written by the same agent that built 1C-5 and 1C-5b; the plan has had no independent review.
> **Evidence classes used below:** (L) executed locally in this session; (F) read from a file in the repository; (N) not verified.

## 1. What the sources say 1C-6 is

| Source (F) | Statement |
|---|---|
| `docs/phase-1a/H-phase-1b-1f-execution-plan.md` line 42 | `1C-6 | D24 Resource core (CC-02/CC-03) | Overlap exclusion constraint tests` |
| same file, CC-02 / CC-03 | Employee and Resource cores move to 1C; D24 Facility and Asset Management is added as a domain |
| `A-capability-matrix.md` | CAP-D24-01 (rooms, zones, courts, pools, lockers as bookable Resources) = **1C core**. CAP-D24-02 (equipment, maintenance) and CAP-D24-03 (closures, blackout dates) = **1E** (dose 1E-11) |
| `D-data-ownership-matrix.md` | D24 owns Resource, Equipment, Closure; consumers D13 and D07. **Booking, ClassSession, Waitlist belong to D13**, not D24 |
| `B-domain-architecture.md` | D24 depends on **D02 only**; D13 depends on D24 (CAP-D13-03 resource conflict checks, phase 1E) |
| `1B-REVIEW-PACK.md` | U-02 (adopt D24) and U-04 (Resource core in 1C) were accepted |
| `E-adrs.md` ADR-24 | still labelled "proposed" although U-02 was accepted (a documentation fix is part of 1C-6) |
| `G-risks-and-missing-requirements.md` M-14 | lockers, towels, rentals are 1E |

**Gap found:** no document says *what overlaps* in a Resource core. A resource row does not overlap with anything; an overlap needs a time claim on a resource. Class booking is D13 (1E). So the exit evidence "overlap exclusion constraint tests" needs an owner ruling on which time-claim object D24 owns in 1C-6 (decision D-1).

## 2. Facts established before planning

| Fact | Class |
|---|---|
| No migration 0001 to 0020 uses `EXCLUDE`, `btree_gist` or a range type. 1C-6 would be the first. | F |
| PostgreSQL 16.15 locally has `btree_gist` 1.7; role `app_migrator` (not superuser) created it inside a rolled-back transaction. Installed `WITH SCHEMA public` it adds 0 functions to `core`, so the PG-05 function inventory and test S05 are unaffected. | L |
| Probe on a throwaway table (rolled back, nothing left): `EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'ACTIVE')` rejects an overlapping hold, accepts an adjacent one, accepts the same slot on another resource, and accepts the slot again after the first hold is set to `RELEASED`. | L |
| The CI PostgreSQL service and any production host allowing `CREATE EXTENSION btree_gist` for a non-superuser. | **N** |
| PG-05 inventory (`db/ci/unmodelled_inventory.sql`) has no kind for exclusion constraints (it lists `contype = 'c'` only). An exclusion constraint is seen only through its GiST index line (`indexdef ~ 'gist'`), not through its own name and definition. | F |
| How `prisma migrate diff` reports an exclusion constraint and its GiST index. | **N** (CI only; the 1C-5 prediction of four `DropForeignKey` lines was right, this one has no precedent) |
| Audit function `core.person_operation_audit()` needs a `status` column on the audited table, derives event names from it, and has hard-coded old/new key lists only for `employee` and `employee_branch_assignment`. Another entity gets event names and from/to status but no old/new payload unless the function is replaced a third time (owner approval needed, see D-7). | F |
| PR-2 (`db/ci/person_review_checks.sh`): every uuid/json column without a foreign key, or with "person" in its name, must have a reviewed line in `db/ci/soft-reference-columns.reviewed`. | F |
| Domain graph: D24 depends on D02 only. A foreign key from a D24 table to `core.users` (D01) would not match the documented graph. | F |

## 3. Recommended scope (subject to the rulings in section 6)

All tables in schema `core`, tenant tables: `tenant_id` + composite foreign keys, FORCE RLS with `tenant_isolation` and `platform_admin_all`, soft states instead of DELETE, grants `SELECT, INSERT` plus column-level `UPDATE`, the same pattern as 1C-5 (`departments`).

### 3.1 `core.resources` (CAP-D24-01)
- `id` uuid v7, `tenant_id`, **`branch_id NOT NULL`** (composite FK to `core.branches`), `parent_id` optional (composite self FK, same branch, no cycle), `resource_type` text + CHECK, `code` (`^[A-Z0-9_-]{1,32}$`, unique per branch), `name_ar` / `name_en` (at least one), `capacity` int >= 1 (descriptive only), `status` (`ACTIVE`, `INACTIVE`, `ARCHIVED`), `archived_at`, timestamps.
- `branch_id` and `tenant_id` immutable after insert.
- Types (recommended): `ROOM`, `ZONE`, `COURT`, `POOL`, `OTHER`. `LOCKER` waits for 1E (M-14).

### 3.2 `core.resource_holds` (the overlap object)
- `id`, `tenant_id`, `resource_id` (composite FK), `starts_at`, `ends_at` timestamptz (UTC, S07), `status` (`ACTIVE`, `RELEASED`), `released_at`, timestamps.
- `CHECK (ends_at > starts_at)`, a maximum duration cap (value to be ruled, D-9), both bounds mandatory (no unbounded range).
- **`EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'ACTIVE')`**: half-open ranges, so back-to-back holds are legal; a released hold frees its slot; the history row stays.
- No holder column, no Person column, no `created_by` column: the later D13 booking row carries a foreign key **to** the hold (direction D13 to D24), and the actor is recorded by `audit_log`. This keeps D24 dependent on D02 only and creates no Person relationship (see 5).
- Release by UPDATE only (`status`, `released_at`); no DELETE.

### 3.3 Out of scope (stays for the doses named in the plan)
Equipment and maintenance (1E-11), closures and blackout dates (1E-11), locker assignment, towels and rentals (M-14, 1E), class scheduling and capacity-counted bookings (D13, 1E), booking rules, opening hours, recurrence, hold expiry timers, member-facing reservation, any Person or User link, any application endpoint, any UI.

## 4. Concurrency design (lessons of 1C-5b applied up front)

The exclusion constraint itself serialises two overlapping inserts for the same resource: the second waits for the first to finish and then fails with `exclusion_violation` (23P01), or succeeds if the first rolled back. Two further races are the same class as 1C-5 Finding 1 and get an explicit lock protocol from the start:

1. **Hold insert vs resource deactivate/archive.** Insert guard: lock the `resources` row `FOR SHARE`, require `status = 'ACTIVE'`. Deactivate/archive guard: lock the same row `FOR UPDATE`, then refuse while an `ACTIVE` hold with `ends_at > now()` exists. Fixed order: resource row first, then hold rows.
2. **Parent/child (`parent_id`) and branch immutability**: parent row locked `FOR SHARE` on insert/reparent; branch change refused.

Tests are real multi-process (separate `psql` processes, direct connection, barriers read from `pg_stat_activity`), harness cleanup in an `EXIT` trap, as in `db/tests/55_scope_lock_concurrency.sh`. No concurrency claim from single-session tests.

## 5. Person relationship registry classification

The planned tables hold **no Person reference** (no `person_id`, no holder id, no uuid column without a foreign key except the two keys of `resources`/`resource_holds` themselves). Therefore: **no `person_relationship_registry` rows are added, nothing becomes `MERGE_BLOCKING`, and `core.employees` stays `MERGE_BLOCKING`.** PR-1 and PR-2 must still pass; PR-2 gets no new candidate lines because every uuid column has a foreign key. If the owner rules that holds must name a Person (D-8), the column becomes a registry row needing a classification chosen on purpose, and Person merge/unmerge stays NOT PRODUCTION-ENABLED regardless.

## 6. Decisions requiring the owner's ruling before any code

| # | Decision | Options | Recommendation |
|---|---|---|---|
| **D-1** | What overlap does 1C-6 enforce? | **A**: `resource_holds`, an exclusive time claim per resource (this plan). **B**: non-overlapping availability windows per resource, no claim object. **C**: no overlap object in 1C-6; defer the constraint to D13 in 1E and change the 1C-6 exit evidence | **A**: keeps the guarantee in the database where D13 and D07 cannot bypass it, and matches the exit evidence |
| **D-2** | Resource types | `ROOM, ZONE, COURT, POOL, OTHER`; add `LOCKER` now (thousands of rows, assignment logic is 1E) | Exclude `LOCKER` until M-14 |
| **D-3** | Exclusive use only? | Constraint models one user at a time; shared capacity (a pool hosting several classes) is **not** modelled in 1C-6 | Exclusive only; capacity counting belongs to D13 (CAP-D13-03) |
| **D-4** | Ownership and code scope | `branch_id` mandatory and `code` unique per branch; or tenant-level resources allowed | Branch mandatory, code unique per branch |
| **D-5** | Hierarchy (`parent_id`: zone contains courts) | include now with cycle/same-branch guards; or leave for later | Include (small, and D13 rooms need it); say no if you want a flatter first cut |
| **D-6** | `btree_gist` dependency | accept `CREATE EXTENSION btree_gist WITH SCHEMA public` inside migration 0021; or no extension (no safe alternative exists for `uuid WITH =` in a GiST exclusion) | Accept. **Needs your fact:** the production PostgreSQL host (U-05 says design for a dedicated DB later) and whether it permits this extension for a non-superuser. CI behaviour is verified only after the first CI run |
| **D-7** | Permissions and audit | (a) like 1C-5: no new permission codes, database layer only, application authorisation tracked for Phase 2; or add `resource.manage` codes now. (b) audit reuse **without** replacing `person_operation_audit()` (event names + from/to status only); or authorise a third replacement to add old/new keys | (a) no codes now, as for employees; (b) reuse unchanged; no replacement without your approval |
| **D-8** | Does a hold name who or what it is for? | none (this plan); an opaque `holder_kind/holder_id`; a Person reference | None. D13 will point **to** the hold. An opaque uuid becomes a PR-2 soft-reference hazard; a Person column triggers registry classification |
| **D-9** | Hold limits | maximum duration (for example 24 h), whether past-dated holds are allowed, whether a hold may be edited (extend/shorten) or only released and recreated | Maximum 24 h; reject a hold whose `ends_at` is already in the past at insert; no edit, only release and recreate |
| **D-10** | CI tooling | add an `exclusion` kind to `db/ci/unmodelled_inventory.sql` so the constraint name and definition are pinned, not only its GiST index | Approve (changes the pinned list by the new lines only) |

## 7. Planned artefacts (not created)

| Area | Planned file / change |
|---|---|
| Migration | **exactly one** forward-only `db/migrations/0021_core_resource_core.sql` (extension, two tables, guards, RLS, grants, audit triggers). Migrations 0001 to 0020 untouched |
| Tests (single session) | `db/tests/56_resource_core.sql`: structure, RLS, grants, constraints, immutability, audit rows, exclusion boundaries (overlap, adjacent, released, other resource, tenant isolation). Ids `RC-*` |
| Tests (multi process) | `db/tests/57_resource_overlap_concurrency.sh`: simultaneous overlapping inserts (one wins, loser 23P01, rollback-then-retry), N sessions on one slot, adjacent and independent resources do not block, insert vs deactivate both orderings, `parent_id` and branch cases. Ids `RO-*`. Wired into `db/run_tests.sh` |
| PG-05 | `db/ci/unmodelled-objects.expected`, `unmodelled-coverage.map`, optional `unmodelled_inventory.sql` change (D-10), `prisma-diff-allowed.expected` for what CI shows |
| Prisma | mirror models `Resource`, `ResourceHold` only to keep SQL authority and typed access; no Prisma migration; `prisma validate/generate` in CI |
| Docs | new `docs/phase-1c/RESOURCE-CORE.md`; `PROJECT-LOG.md`; `ACCEPTANCE-GATE.md`; ADR-24 status fix; domain-graph check unchanged |

## 8. Acceptance criteria (each proved by an executed test or CI log)

1. Exactly one new migration; 0001 to 0020 byte-identical (`git diff --name-status`).
2. Overlapping active holds on one resource cannot both commit under real simultaneous sessions; adjacent holds can; released slots are reusable; different resources and tenants never block each other.
3. A hold cannot be inserted into an inactive/archived resource, and a resource with a live future hold cannot be archived, under both orderings of two real sessions.
4. RLS forced on both tables; cross-tenant read and write denied; no `SECURITY DEFINER` function added (six remain).
5. PG-05 inventory equals the pinned list, coverage map has every new object covered or explicitly documented, `prisma validate/generate` pass, Prisma diff shows only pinned differences.
6. SQL suite passes direct, pool 1 and pool 2 with the assertion count reported as counted, not predicted.
7. PR-1 and PR-2 pass with no new registry row and no new soft-reference line, or each such line explained.
8. Evidence report separates (1) executed locally, (2) CI logs, (3) previous runs not reproduced, (4) not verified. A defect exposed by a test stops the work and is reported.

## 9. Risks

| Risk | Note |
|---|---|
| `btree_gist` unavailable or not permitted on the production host | N: verified only locally; decide D-6 with the real host |
| Prisma diff treats the exclusion constraint / GiST index in an unknown way | N: first occurrence; handled by the pin mechanism, learned from CI |
| Application authorisation absent (D-7a) | the database layer lets any runtime session of a tenant create resources and holds, as it does for employees; tracked for Phase 2, not closed |
| Self-review | the same agent plans, builds and reviews; independent review is the owner's control |

## 10. Still open and unchanged

PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 application half. Person merge and unmerge: NOT PRODUCTION-ENABLED. `core.employees` (any status) remains MERGE_BLOCKING. Status line: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. No 1C-7, no Phase 2.
