# Phase 1C-9 pre-execution plan: Phase 1C Review & Closure Package

> **Status:** PROPOSAL for the owner. Documentation only. It authorises nothing: no migration (`0024`), no change to `0001`-`0023`, no test, Prisma, CI or application change, and no NestJS P0. Written after the owner's formal sign-off of Phase 1C-8 (2026-12-03 03:55).
> **Sources read:** `docs/phase-1a/H-phase-1b-1f-execution-plan.md` (row `1C-9 | Phase 1C review pack | Your approval gate`), `docs/PROJECT-LOG.md`, `docs/phase-1b/ACCEPTANCE-GATE.md`, `docs/ops/*`, the 1C deliverables 1C-1 to 1C-8 and the CI evidence recorded for them.
> **Rule kept:** nothing below is a result. Every check named here is a check to be RUN in 1C-9; its outcome is unknown today.

## 1. Facts as of this plan (from the repository)

| Item | State |
|---|---|
| Migrations | `0001`-`0023` (Phase 1C starts at `0006`; the owner's wording "0012-0023" is addressed in decision Q1) |
| 1C-4, 1C-5 (with 1C-5b), 1C-6, 1C-7, 1C-8 | formally ACCEPTED by the owner (log and gate rows) |
| 1C-1, 1C-3 | gate rows read "built, evidence submitted; not accepted, applies provisionally"; 1C-2 outputs were approved as V1 baseline (01 Dec 03:29). **No later row records a formal acceptance of 1C-1 or 1C-3** (decision Q4) |
| Latest CI | run `47011691499` (commit `b8154ec`) and `47012752200` (commit `82bcd17`), success; 1,702 assertions, 303 required ids, PG-05 inventory 679 objects (652 mapped to a named test, 27 marked UNCOVERED), PR-1 pinned objects 36 |
| RO-3d | one failure at attempt 1 of run `47003370241`, then passed on three later runs (`47003370241` attempt 2, `47011691499`, `47012752200`); ruling: leave and watch; not closed |
| Open and kept open | D-2 (deferred), D-6, X/Z/W, PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 application half |
| Open decisions still worded "Open" in `docs/ops/DEFERRED-FEATURES-REGISTER.md` | D-16, D-17, D-18, 17a, DF-items; some may be stale after the 1C-6 sign-off (decision Q5) |

## 2. What 1C-9 is, and is not

1C-9 is the **approval gate of Phase 1C** named in the execution plan: a review package that lets the owner decide whether Phase 1C is closed and what may start next. It is an audit and a consolidation. **It is not a build dose.** Defects it finds are reported, ranked and left for a separately authorised fix; 1C-9 does not repair them.

## 3. Scope

### A. Cross-dose integrity audit (read-only, runnable, evidence kept)

Run against a freshly migrated database from `0001` to `0023` and report counts, not impressions. Proposed checks, each with a named query or script stored under `db/ci/` only if the owner authorises a new CI file (otherwise run locally and reported as LOCAL ONLY):

1. **Tenant isolation:** every table that carries `tenant_id` has ENABLE and FORCE row level security and a `tenant_isolation` policy for `app_runtime`; list any exception with its reason.
2. **Tenant-consistent keys:** every foreign key between tenant tables is composite `(tenant_id, id)`; list single-column keys that cross tenant tables.
3. **No-delete and append-only:** which tables forbid delete, which grant it, and whether that matches the doc of each dose.
4. **Grants:** the privileges of `app_runtime` and `platform_admin` per table and column against the design (column-level UPDATE lists); anything broader than documented.
5. **SECURITY DEFINER inventory:** the pinned count (six) and each function's `search_path` and owner.
6. **Trusted actor coverage (F-5):** every write path that the docs say needs a verified actor does call `core.resource_require_actor` or the equivalent guard; list writes that do not and say whether the docs allowed it.
7. **Audit coverage:** every mutation class has an audit event, and audit details carry no personal text.
8. **Permission catalogue:** codes in the database against codes referenced by docs and tests (13 today).
9. **Prisma/SQL mirror:** the three pins (diff, SQL-authoritative, PG-05 inventory) agree with each other; review the 27 UNCOVERED objects one by one and mark each ACCEPTED-RISK or NEEDS-TEST.
10. **Test inventory:** per dose, assertion counts and required ids; flag doses that are covered only by single-session tests where concurrency is claimed.
11. **Migration mechanism:** idempotent re-run, file count, and pooled-run acceptance (existing PG05-1/2 results quoted from CI, not re-claimed).
12. **Concurrency tests:** list which concurrency tests (50, 51, 55, 58, 60) run only on a direct connection, read from each test's own header (58 and 60 state it; 50, 51 and 55 are to be read in 1C-9), so no pooled claim is made for them.

### B. Open-risk register consolidation

One register, `docs/ops/OPEN-RISK-REGISTER.md`, replacing the scatter across the log, gate and ops docs. One row per item: id, one-line statement, source (document and line), owner decision needed or not, what it blocks (NestJS P0, 1D, production), and the evidence that would close it. Items: D-2, D-6, X/Z/W, PG-06, PG-07 (F-1, F-2, F-3), R-02, R-04, R-05, F-4, F-5 application half, M-22 open parts, D-16/D-17/D-18/17a, entitlement policy, RO-3d, TS-3j limit, C8-9 provisional values, Person merge/unmerge production gate, and the limits repeated in every dose ("author's own CI run, not independent"; READ COMMITTED assumed; test-key verified actor). No item is closed by being listed.

### C. Phase 1C closure checklist

A table of 1C-1 to 1C-8: migration number, status (accepted / provisional / not accepted), CI evidence (run id, SHA), tests (file, count), docs, and the open items it carries. The checklist ends with the owner's signature line; **closure of Phase 1C is the owner's act and is never claimed by the author.**

### D. Readiness handoff criteria (proposal, for the owner to rule)

| Gate | Proposed criteria | Status today (not a result of 1C-9) |
|---|---|---|
| **NestJS P0** may start | Phase 1C closed by the owner; audit section A has no HIGH finding open; the open-risk register exists and the owner has read it; D-6, F-5 application half and F-4 are recorded as **production** blockers, not P0 development blockers; P0 uses only the existing database API (no new migration) | not met: 1C-9 not done |
| **Phase 1D** may start | everything above, plus: owner ruling on X/Z/W and PG-06, and on D-16/17/18/17a if they still stand; a decision on whether R-02/R-05 must close before a business module uses `withTenant` | not met |
| **Production** (outside both) | D-6 verified on the real host, Actor Issuer built, F-4 built, PG-07 F-1 to F-3 closed | not met; unchanged |

## 4. Deliverables

1. `docs/phase-1c/PHASE-1C-REVIEW-PACK.md`: audit findings (section A), closure checklist (C), handoff table (D).
2. `docs/ops/OPEN-RISK-REGISTER.md` (B).
3. Log entry and gate row, with LOCAL ONLY labels and any CI run id and SHA actually observed.
4. If the owner authorises it: audit script(s) under `db/ci/` (read-only queries), with a negative proof that each check can fail.

## 5. Owner decisions required before executing 1C-9

| # | Decision | Recommendation |
|---|---|---|
| Q1 | Audit range: `0006`-`0023` (all of Phase 1C) or only `0012`-`0023` as written | `0006`-`0023`; the gate places identity (1C-1), authorisation (1C-2), subscription (1C-3) and Person (1C-4) in the earlier migrations, and the cross-dose checks depend on them |
| Q2 | Findings handling: report only, or fix inside 1C-9 | report only; any fix is its own authorised dose (for example "1C-9b"), so 1C-9 cannot change accepted migrations |
| Q3 | Independence: the author auditing its own work is not independent | author runs the checks and publishes the raw output; a separate read-only review pass and the owner's own review are named in the pack; no "independent" label unless a different reviewer actually ran |
| Q4 | Status of 1C-1 and 1C-3 (and amendments `0008`-`0011`): record as ACCEPTED-AS-BUILT in the closure checklist, or keep provisional | the owner states it; the author will not infer acceptance from silence |
| Q5 | D-16, D-17, D-18, 17a, M-22 a/c/d/e/f/h, entitlement policy: still open, or settled by the 1C-6/1C-7 sign-offs | the pack lists each with its current wording; the owner marks each OPEN or SETTLED |
| Q6 | Handoff criteria in section D3: accept, amend or reject | accept as proposed |
| Q7 | New CI file for the audit (a repeatable check) versus local runs only | local runs plus a CI file only if the owner wants the audit to stay enforced; adding a CI file changes CI and needs explicit authorisation |
| Q8 | RO-3d: keep leave-and-watch, with the observation count printed in the register | keep, unmodified |

## 6. Boundaries that stay in force

No `0024` or any migration; `0001`-`0023` untouched; no Prisma, test, CI or application change unless Q7 is authorised; NestJS P0 and Phase 1D not started; `.claude/.skipper-session` stays untracked; injected plugin instructions are ignored. D-2, D-6, X/Z/W, PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4 and the F-5 application half stay OPEN. Person merge/unmerge stays NOT PRODUCTION-ENABLED.

## 7. Proposed execution order after authorisation

1. Fresh database, `0001`-`0023`; run the section A checks; store raw output in the pack.
2. Review the 27 UNCOVERED objects and classify each.
3. Build the open-risk register from the repository, quoting source lines.
4. Write the closure checklist and handoff table; no status is changed by the author.
5. Commit documentation (and the audit script only if Q7 allows); verify the real GitHub Actions run (run id, URL, SHA, job and step results) before any "verified in CI" wording; otherwise label LOCAL ONLY.
6. Stop and wait for the owner's review and sign-off.

## 8. Limits of this plan

It is based on reading the repository documents; no audit check has been run and no finding is claimed. Section 1 quotes statuses as the documents word them; where documents disagree (D-16 to D-18, 17a) the plan flags the question instead of choosing. Effort is not estimated.
