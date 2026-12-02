# Phase 1C-6 classification of items (Annex 21.1)

> **Corrected in part by `PHASE-1C-6-CLASSIFICATION-ADDENDUM-1.md` (items 7 and 17; release authorisation gap). Where they differ, the addendum governs. Not approved as final.**

> **Documentation only, authorised 2026-12-02 20:20.** No implementation is authorised; **0021 is not authorised.** Classification does not approve any item. Source of every item: `PHASE-1C-6-FINAL-PREEXECUTION-PLAN.md` (the plan) and the owner's decisions of 20:11 and 20:20. Register entries: `docs/ops/DEFERRED-FEATURES-REGISTER.md`.

| # | Item | Current decision or requirement | Class | Why | Keep now so later development is not blocked | Revisit when |
|---|---|---|---|---|---|---|
| 1 | `core.resources` and `core.resource_holds` with FORCE RLS, composite tenant keys, no DELETE | Approved direction (D-1); plan sections 3 | Foundation | The domain cannot exist without them | Tenant keys and soft archive; no owner or Person column | Never; extend by additive migration |
| 2 | Overlap exclusion constraint on ACTIVE holds (`resource_id =`, `tstzrange(starts_at, ends_at, '[)') &&`) | Planned; the only source definition of 1C-6 is "overlap exclusion constraint tests" | Foundation | Double booking cannot be prevented reliably by application code | Half-open ranges; released slots reusable | After D-6 and CI proof |
| 3 | `btree_gist` extension | **D-6 open** | Open Policy Decision | Depends on the production host and extension permission, unverified there | Nothing is merged on an assumption; first CI run is the proof | The owner names the host; permission verified |
| 4 | Finite bounds and `ends_at > starts_at` | Approved (D-9c) | Foundation | Prevents unbounded or inverted ranges | CHECK constraints only | Never |
| 5 | Booking window, maximum duration | Not adopted (D-9b); **no arbitrary limit** | Open Policy Decision (DF-02) | No documented requirement | No limit in the schema | A written requirement |
| 6 | Hierarchy: no cycle, same branch, no depth cap | Approved (D-5b) | Foundation | Cycle and concurrency protection are mandatory | Branch-keyed lock protocol; real opposing-update tests | Never |
| 7 | Parent and child booking behaviour (ancestor status) | **D-16 unresolved** | Open Policy Decision (DF-03) | The owner rejected a blanket rule | A tenant-scoped parent reference only; no behaviour rule adopted | The owner rules A, B or C |
| 8 | Non-bookable grouping parent | Not decided | Deferred Feature (DF-04) | Undocumented | Option A can be relaxed later by a flag | After D-16 |
| 9 | Hold lifecycle ACTIVE to RELEASED, one way, no reactivation | Agreed (Revision 1 and 2) | Foundation | The release path and audit depend on it | Status CHECK and update guard | Never |
| 10 | Trusted release function (R3) and the S05 pin change six to seven | Design and exception approved; **writing it is not authorised** | Foundation | A runtime role must not release holds directly | Owner `app_migrator`, fixed `search_path`, no dynamic SQL, EXECUTE revoked from PUBLIC, no tenant or branch bypass | Authorisation of 0021 |
| 11 | Audit: ordinary events by triggers; `security.resource_hold.release` in the same transaction, release fails if audit fails | Approved (owner, 20:11) | Foundation | The audit must not be lost or forged | `person_operation_audit()` is not replaced again | Never |
| 12 | Trusted actor mandatory, fail closed | Approved (D-15) | Foundation | Caller-supplied actor ids are never trusted | Tests use `assume_actor`; **no resource operation in a real environment before an issuer exists and the needed part of F-5 is closed** | F-5 application half closed |
| 13 | Release permission code `resource.hold.release` | **D-17: needs the owner's explicit confirmation** (recommendation only) | Open Policy Decision | Without a permission, branch authority cannot be checked | No code is seeded until confirmed | The owner decides |
| 14 | Hold creation as a direct verified-actor INSERT | **D-18: needs the owner's explicit confirmation** (recommendation only) | Open Policy Decision | Avoids an eighth definer function; unconfirmed | No second definer function is planned | The owner decides |
| 15 | `supersedes_hold_id` | Deferred (D-11) | Deferred Feature (DF-01) | Not a proven foundational need | One-way release plus atomic reschedule keep it possible | D13 reschedule design (1E) |
| 16 | Hold ownership and the release guard by session | D13 association, option B, not final | Future Extension (DF-08) | Needs the D13 model | The release function reads no owner | The D13 model exists (1E) |
| 17 | Capacity | Descriptive only, not a guarantee | Future Extension | Enforcement belongs to D13 | A positive integer column, no constraint that uses it | D13 |
| 18 | Equipment, maintenance, closures, lockers, rentals, opening hours, recurrence, hold expiry | Out of scope | Deferred Feature (DF-05, 06, 07) | No requirement; no table | `resource_type` extendable by additive migration | The owning phase |
| 19 | PG-05 `exclusion` inventory kind and Prisma observation | Planned (D-10) | Foundation | The pinned inventory must see the new constraint | Observe the Prisma diff in CI first | First CI run |

## Not changed

Decisions of earlier phases are not reopened. Migrations 0001 to 0020 untouched. Open: PG-06, PG-07, R-02, R-04, R-05, F-4, F-5 (application half). Person merge/unmerge not production-enabled. Independent review of 1C-5b not evidenced.
