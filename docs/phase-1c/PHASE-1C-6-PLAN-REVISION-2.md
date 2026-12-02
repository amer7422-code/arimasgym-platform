# Phase 1C-6 Plan, Revision 2 (owner review of 2026-12-02 19:57)

> **Status: DOCUMENTATION ONLY. NO IMPLEMENTATION AUTHORISED.** Supplements Revision 1 and the first plan; where they differ, this revision governs. Revision 1 was accepted by the owner as a clarifying document, not as final approval of the 1C-6 design. No migration, SQL, test, Prisma or application file is created or changed. Written by the agent that built 1C-5/1C-5b: no independent review.
> **Evidence classes:** (L) executed locally; (F) read from a repository file; (N) not verified.

## 1. Decisions defined before any value is chosen (D-5b, D-9b, D-11)

The owner asked for each decision to be defined (what, scope, effect) before a value is picked.

**D-5b, hierarchy depth limit.**
- *What:* a maximum number of ancestor levels the hierarchy trigger accepts for `core.resources.parent_id`.
- *Is it needed for correctness?* No. The ancestor walk that rejects a cycle terminates on its own when it records visited ids (or uses PostgreSQL's `CYCLE` clause), whatever the depth.
- *Effect of no limit:* the cost of one parent change grows linearly with chain length; reads are unaffected.
- *Effect of a limit:* a hard error for legitimate deep structures, and an arbitrary number in the schema.
- **Recommendation: no limit in 1C-6**, as the owner prefers. Reconsider only with evidence, for example a measured walk on a long synthetic chain (not run; N).

**D-9b, "validity window" on hold times.**
- *What it would be:* a CHECK that `starts_at` and `ends_at` lie inside fixed calendar bounds, to catch typing errors (year 20260 instead of 2026).
- *What it is not:* it is not a policy on how far ahead a booking may be made, and not a hold expiry; those are D13 tenant policy.
- *Problem:* any fixed bound is an assumption with no source.
- **Recommendation: do not adopt the window.** Replace it with a **structural** rule that has no business meaning: both bounds must be finite (`isfinite`), because an infinite upper bound would block a resource forever under the exclusion constraint. Called D-9c; the owner may also decline it.

**D-11, `supersedes_hold_id`.**
- *What:* a nullable column on `core.resource_holds`, a composite self-foreign-key `(tenant_id, supersedes_hold_id)`, set at insert only, immutable afterwards, naming the earlier hold that a reschedule replaced.
- *Why it could help:* a traceable chain of replacements from D24 data alone (audit, support questions).
- *Cost:* one more column and FK on the table that carries the exclusion constraint; no cycle is possible because the target must already exist at insert and the column never changes; PR-2 raises no soft-reference candidate because it has a foreign key.
- *Why it may be unnecessary:* the D13 association table (Revision 1, option B) keeps one row per replaced hold and already gives the chain; the audit rows also record both ids.
- **Recommendation: not in 1C-6.** Add in 1E only if D13 shows a need.

## 2. Hold release and audit: the trusted-path problem (D-14, D-7b, D-15)

The owner's review is right on the central point: a hold with no owner reference cannot, by itself, tell whether a release request comes from the right party, and relying only on the application layer is not enough if there is direct database access or more than one execution path.

**What the repository already provides (F):**
- Actor identity is now a **verified** assertion: `core.assume_actor(token)` plus `core.current_actor_id()` re-verifying on every call; the old `set_actor` is gone (migration 0017, `ACTOR-TRUST-BOUNDARY.md`). The database half of F-5 is built; the issuer and the application half are **not** (F-5 stays open, limit 7 in that document: no issuer exists yet).
- Six `SECURITY DEFINER` functions exist and test S05 pins that exact set. Convention 9 says none otherwise. The person-merge workflow functions are `SECURITY INVOKER`.
- A caller-set GUC is never trusted (lesson of PM-15c); a trusted path must not rely on a flag the caller can write.

**Constraint that decides the design:** with only table privileges, a runtime role that may UPDATE a row can do so directly, and a `SECURITY INVOKER` function cannot give it a right the caller lacks. So a path that is the *only* way to release needs either no UPDATE grant plus a definer function, or accepts that a direct UPDATE stays possible (guarded by triggers only).

| | R1: guarded direct UPDATE | R2: no UPDATE grant, one definer release function | R3: R2 now, D13 becomes the only caller in 1E |
|---|---|---|---|
| Runtime may `UPDATE` holds | yes, columns `status`, `released_at`, `release_reason` | **no** | no |
| Release path | any statement passing the triggers | `core.release_resource_hold(hold_id, release_reason)` only | in 1E a D13 function verifies the association and permission, then calls the D24 function; the D24 function is then revoked from runtime |
| New `SECURITY DEFINER` | none | **one (the seventh); S05 pin 6 to 7; owner exception needed** | same as R2 |
| ACTIVE to RELEASED only, no reactivation | trigger | function and trigger | same |
| Verified actor required | trigger calls `core.current_actor_id()`, null refuses | same | same |
| Owner of the hold checked | no | no (D24 has no owner reference) | **yes, in D13, 1E** |
| Needs issuer to be usable in production | yes (a verified actor is mandatory) | yes | yes |

**Recommendation: R3.** It follows the owner's list: D24 owns the time record and its states; D13 owns the relation; release goes through a trusted path; the transition is one-way; no reactivation; no direct update from general application paths. It requires one owner-approved exception to the S05 rule (new definer function, following the 0017 conventions: owned by `app_migrator`, `search_path = pg_catalog, pg_temp`, no dynamic SQL, execute granted to the runtime role only, pinned by S05).

**Honest limits that remain after R3 in 1C-6:**
1. Until D13 exists, any verified actor with the future application permission can release any hold of the tenant; D24 cannot know the owner. Closed only in 1E.
2. Because a verified actor is mandatory and no issuer exists, **holds cannot be created or released in a real deployment until the Phase 2 issuer exists**; tests use `assume_actor` with a test key as the existing suites do. This is consistent with F-5 staying open and is the price of not building audit that looks trusted but rests on a forgeable identity.
3. The one-time assertion lasts at most 300 seconds and is spent per transaction; a reschedule is one transaction, so one assertion covers release plus insert.

**Audit (D-7b), what must be recorded:** actor (verified), operation, reason, entity id, previous and new values (status, times, resource). Options:
- **A: third replacement of `core.person_operation_audit()`** adding resource and hold keys. Needs owner approval (it is the function both 1C-5 entities use); risk of regressing 1C-5 behaviour, mitigated by its existing tests.
- **B: a dedicated definer audit function** (an eighth definer, S05 pin 7 to 8). No change to the existing function; two more definer functions in total.
- **C: AFTER triggers (`SECURITY INVOKER`) writing ordinary `core.audit_log` rows** with `core.current_actor_id()`, the reason from the hold's own `release_reason` column (enumerated codes, immutable once set) and old/new from `OLD`/`NEW`. No new definer. Limit: the `security.*` namespace stays unwritable by these triggers, and a runtime role that can insert into `audit_log` can also write ordinary rows of its own, so they are weaker evidence than `security.*` rows.
**Recommendation: C for resources, A or B for holds' release** (the one place the owner called out as high impact), so the release row is a `security.*` row. Decision for the owner; the first plan's "do not replace the audit function without approval" stands until then.

**D-15, verified actor mandatory for create and release of holds:** recommend yes (fail closed), same as the person-merge workflow.

## 3. Parent and child resources: what the database does and does not do (D-13)

My reading of the owner's point: the exclusion constraint compares `resource_id` for equality, so it cannot detect that a hold on a pool overlaps a hold on one of its lanes. That conflict must be checked in D13 with the hierarchy (CAP-D13-03). D24 stays independent and says so. If the owner meant the opposite (D24 must block it), that needs a different design (a closure table of descendants and a trigger) and is not in this plan.

Tests in 1C-6 that **prove the documented behaviour**, not a guarantee:
- RH-5 parent hold, then child hold over the same period: both succeed (independent).
- RH-6 child hold, then parent hold: both succeed.
- RH-7 two different children, same period: both succeed.
- RH-8 reparent a resource while it has ACTIVE holds: allowed, holds unchanged, audited; D13 must re-evaluate conflicts (its duty, 1E).
- RH-9 hold on a resource whose ancestor is INACTIVE or ARCHIVED: stated rule needed (**D-16**: recommend the hold check looks only at the resource itself, not its ancestors, to keep locks single-row; D13 decides what an inactive zone means).
Plus the real two-session tests of Revision 1 (opposing parent updates, status versus hold, both orderings).

## 4. The three approvals, kept separate (gate accuracy)

| # | Approval | Status |
|---|---|---|
| 1 | **Delivery acceptance of 1C-5 and 1C-5b** (migrations 0018 to 0020, evidence CI runs 46913516117 and 46932080351) | Stated by the owner at 19:35; recorded as the owner's statement, not as an independent-review outcome |
| 2 | **Closure of the independent review of 1C-5b** | **Not evidenced.** No review report of 1C-5b exists in the repository or was shown to the agent. Open. Whether (1) stands without it is the owner's decision |
| 3 | **Permission to enable Person merge and unmerge in production** | **No.** Requires F-5 closed with independent evidence (issuer, application half), tenant-context enforcement, and the clinical and financial domain handlers; `core.employees` stays MERGE_BLOCKING |

Accepting (1) does not close F-5 and does not enable (3). The gate row is updated to show this table.

**What can be checked about commit `82e6f0d` independently of this report:** `git show --stat 82e6f0d` lists three documentation files (127 insertions, 1 deletion), and `git diff --stat 3fb86bb 82e6f0d -- db` is empty, so nothing under `db/` changed between the 1C-5b code commit and now (both read here, L). The owner can repeat the same two commands.

## 5. D-6, the PostgreSQL host

Question for the owner (a fact I cannot derive): is production a PostgreSQL server you run yourself (a VPS), or a managed PostgreSQL service from a cloud provider, and which one?
- **Why it matters:** managed services restrict which extensions a non-superuser role may create. `btree_gist` is, to my general knowledge, among the commonly allowed ones, but that is not verified here (N) and differs by provider and plan.
- **Evidence now (L):** locally, the non-superuser `app_migrator` created it (inside a rolled-back transaction) and it added no function to `core`. **Not yet shown:** the same in the CI service container and on the production host. The first CI run of the future migration is the CI proof; if the extension cannot be installed there, work stops and is reported. Nothing is merged on the assumption it works.

## 6. Decisions, status after the owner's 19:57 recommendations

| # | Item | Status |
|---|---|---|
| D-5b | Depth limit | defined; **recommend none** (agrees with the owner) |
| D-6 | `btree_gist` | conditional approval; **waiting for the host answer and CI proof** |
| D-7b | Audit of resources and holds | **database level**, as the owner recommends; mechanism A, B or C open (section 2) |
| D-9b | Validity window | defined; **recommend not adopting**; D-9c (finite bounds) proposed instead |
| D-11 | `supersedes_hold_id` | defined; recommend no for 1C-6 |
| D-12 | INACTIVE/ARCHIVED with future ACTIVE holds | **refuse both** (owner and plan agree) |
| D-13 | Parent and child independent in D24 | owner agrees; tests RH-5 to RH-8 added |
| D-14 | Release path (R1, R2, R3) | **new; needs the owner's ruling and an S05 exception for R2/R3** |
| D-15 | Verified actor mandatory | **new; recommend yes** |
| D-16 | Ancestor status ignored by hold insert | **new; recommend yes** |

## 7. What stays unchanged

Migrations 0001 to 0020 byte-for-byte; no 0021; no tests or code; no 1C-7. Open: PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 (application half). Person merge/unmerge NOT PRODUCTION-ENABLED. Status line "PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING". After the owner settles the points above, a **final pre-execution plan** is issued for review before any new authorisation.
