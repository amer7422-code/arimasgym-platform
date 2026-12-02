# Deferred Feature Register (Annex 21.4)

> **Corrected in part by `docs/phase-1c/PHASE-1C-6-CLASSIFICATION-ADDENDUM-1.md`: DF-04 is conditional on D-16; DF-08 gains a release gate; the capacity column is an open decision. The addendum governs. Not approved as final.**

> **Documentation only. Authorised by the owner, 2026-12-02 20:20.** Listing a feature here does **not** approve it, schedule it or create any table, function or code for it. A feature is never "implemented" because its foundation exists (21.4). Open policy decisions stay open until the owner decides them.
> **Evidence classes:** (F) read from a repository file; (N) not verified.
> **Classes:** Foundation = needed now, the domain cannot be built without it; Future Extension = must not be blocked, nothing built now; Deferred Feature = not built, no table or function; Open Policy Decision = needs the owner's decision before adoption.

Scope of this first version: only items that came up in the 1C-6 planning. Other domains are **not** entered; adding them needs the owner's instruction.

| ID | Capability | Owning domain | Class | Required foundation (kept now) | Dependencies | Security class | Financial impact | Data model implication | Planned phase | Activation conditions | Acceptance criteria when activated |
|---|---|---|---|---|---|---|---|---|---|---|---|
| DF-01 | Hold supersession (`supersedes_hold_id`: a new hold records which hold it replaces) | D24 Resource | Deferred Feature | Release path is one-way ACTIVE to RELEASED and audited; atomic reschedule is possible in one transaction without the column | D13 reschedule workflow (1E) | Internal | None | One nullable self reference on `resource_holds`, additive migration | Not before 1E | D13 shows reschedule history cannot be rebuilt from the release and create audit events | Owner approves; added by a new additive migration; history query tested |
| DF-02 | Booking window and maximum duration policy | D24 / D13 | Open Policy Decision (no documented requirement) | Finite bounds and `ends_at > starts_at` only; **no arbitrary limit** | A documented domain requirement | Internal | Possibly (pricing by duration) | A policy table or config, not a column check | 1E or later | A written requirement from the owner naming the rule and its source | Owner defines the values; tests per rule |
| DF-03 | Resource hierarchy operational semantics (a parent that gates its children) | D24 Resource | **Open Policy Decision (D-16, unresolved)** | Tenant-scoped self reference, no cycle, same branch, no depth cap (D-5b, approved) | D-16 ruling; D13 parent and child conflict check (CAP-D13-03) | Internal | None | Option C would add a column; A and B add none | Decided before 0021 | Owner rules option A, B or C | Ancestor behaviour tests as in the final plan, section 2 and 9 |
| DF-04 | Organisational-only resource grouping (not bookable, does not gate children) | D24 Resource | Deferred Feature (depends on DF-03) | Nothing now; option A can later be relaxed by a flag without invalidating holds | DF-03 | Internal | None | A flag on `resources` | After DF-03 | A documented requirement for a non-bookable grouping | Flag tested against hold creation and status changes |
| DF-05 | Equipment, maintenance and closures as resource states | D24 / 1E-11 Closures | Deferred Feature | INACTIVE and ARCHIVED states and the future-hold refusal rule (D-12) | 1E-11 | Internal | Possible (refunds) | Separate domain tables | 1E-11 | Closures requirement approved | Out of scope here |
| DF-06 | Lockers, towels and rentals as resources | D24 Resource | Deferred Feature | `resource_type` is a text CHECK, extendable by an additive migration; LOCKER excluded (M-14) | A documented rental requirement | Internal | Yes | New type value, possibly a separate table | Not scheduled | Owner requirement | Not defined |
| DF-07 | Opening hours, recurrence, hold expiry | D24 / D13 | Deferred Feature | None needed; holds are explicit ranges | D13 | Internal | None | Separate tables | 1E or later | Owner requirement | Not defined |
| DF-08 | Ownership of a hold (which session claimed it) and the release guard | D13 | Future Extension | The release function does not read or write any owner; D13 association is option B (own table), **not final** until the D13 model exists | D13 model (1E) | Internal | None | D13-owned association table, no change to D24 | 1E | The D13 model exists | D13 verifies association and actor permission, then calls the D24 release function |
| DF-09 | Loyalty points and rewards against resource usage | D-loyalty (later module) | Deferred Feature | Not a 1C-6 concern; ledger and idempotency foundations belong to the finance phases | Finance ledger | Financial | Yes | Ledger entries | Advanced modules | Owner requirement | Not defined |

## Entered items that are owner decisions, not features

These are listed so they are not lost; none is a feature and none is approved by being listed.

| ID | Item | Status |
|---|---|---|
| D-6 | `btree_gist` in the production PostgreSQL environment | **Open**, until the hosting is decided and the permission verified there (L only locally; CI and production (N)) |
| D-16 | Operational versus organisational parent | **Open** (DF-03) |
| D-17 | One release permission code `resource.hold.release`, assigned to no system role | **Open: needs the owner's explicit confirmation.** The agent's recommendation is not an approval |
| D-18 | Hold creation as a direct verified-actor INSERT with an ordinary audit event, no second definer function | **Open: needs the owner's explicit confirmation.** The agent's recommendation is not an approval |
