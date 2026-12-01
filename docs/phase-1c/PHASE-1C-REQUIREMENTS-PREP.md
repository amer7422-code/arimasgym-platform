# Phase 1C Requirements Preparation (decisions answered; doses 1C-1..1C-4 built, 1C-5 onward not started)

> **Status 2026-12-01:** "Proceed to Phase 1C" was received (00:53). Sections 2-4 below are the original preparation text, kept as the record of the questions; the owner's answers are in `docs/phase-1b/ACCEPTANCE-GATE.md` ("Prerequisites before Phase 1C") and `docs/PROJECT-LOG.md`. Doses 1C-1, 1C-2, 1C-3 and 1C-4 are built; **1C-5 onward has not started** (no authorization given). Nothing here is a decision unless the gate file or the log records it.
> Source of scope: `docs/phase-1a/H-phase-1b-1f-execution-plan.md` (doses 1C-1..1C-9) and the open-requirement register `docs/phase-1a/G-risks-and-missing-requirements.md`.

## 1. What Phase 1C contains (from the approved plan)

| Dose | Content | Exit evidence |
|---|---|---|
| 1C-1 | D01 users, credentials, sessions, refresh tokens, MFA, mobile devices | token rotation and reuse tests |
| 1C-2 | D03 roles, permissions, assignments, scope, approval policy | deny-by-default tests — **built, CI green (run 46550505177, commit 16bb148); outputs approved by the owner 2026-12-01 03:29 as V1 baseline; department scope waits for D18; amended by migration 0008 (two-person rule, no escalation)** |
| 1C-3 | D02 tenant subscription, plan, entitlement, platform invoice (separate from tenant finance) | separation tests (no cross reads) — **built, CI green (run 46555162702, commit 9a38d38); submitted, not accepted; open points in the gate file ("Dose 1C-3 status")** |
| 1C-4 | Person model (M-10) and consent tables | merge and uniqueness tests — **built, CI green (run 46558287893, commit c814b0f); submitted, not accepted; open points in the gate file ("Dose 1C-4 status"); amended by migration 0010 (owner addendum 03:54: proposer, approver and assignee of a sensitive role pairwise distinct, superseding the 03:29 reading); gap work of 05:59 (person.merge, three-person merge operation, relationship registry, controlled unmerge) built in migrations 0012-0014, CI green (run 46575387894, commit 6570543), submitted, not accepted** |
| 1C-5 | D18 employee core | RLS and constraint tests |
| 1C-6 | D24 resource core | overlap exclusion-constraint tests |
| 1C-7 | file object metadata, tenant-scoped access | access tests |
| 1C-8 | D14 trainer profile core | tests |
| 1C-9 | Phase 1C review pack | your approval gate |

## 2. Decisions needed before 1C (the five you listed, plus one I noticed)

Each row: the question, what it blocks, my recommendation, and what I need from you. **The recommendations are mine, not decisions.** Where a choice depends on a fact I do not have, I say so instead of choosing.

### M-04 Branch-crossing membership rights
- **Question:** may a member of one branch use another branch, and who decides?
- **Blocks:** the scope model of roles (1C-2) and, later, membership access (1D).
- **Recommendation:** two separate things. (a) *Staff* rights: a role assignment carries a scope, either a set of branches or the whole tenant, enforced by the permission layer (deny by default), while RLS stays at tenant level as it is today. (b) *Member* access: each membership plan declares `SINGLE_BRANCH`, `SELECTED_BRANCHES` or `ALL_BRANCHES`, default `SINGLE_BRANCH`. Only (a) is built in 1C; (b) is recorded now so 1D does not contradict it.
- **I need from you:** do your customers sell all-branch memberships, and is branch-level isolation required in the database (RLS by branch) or is the permission layer enough?

### M-05 Initial role catalogue
- **Question:** which roles ship on day one.
- **Blocks:** 1C-2 seed data and the deny-by-default tests.
- **Recommendation:** permissions are platform-defined codes (`resource.action`); roles are tenant data built from them; a small set of locked system roles is seeded: owner, branch manager, reception, trainer, accountant, sales. The platform operator is separate (database role `platform_admin` already exists) and never a tenant role.
- **I need from you:** confirm or change the six names; say whether tenants may create their own roles in the first release.

### M-06 Staff onboarding and approval flow (**not in your list, tagged 1C in the register**)
- **Question:** how a staff member is invited and who approves them.
- **Blocks:** 1C-1 and 1C-5.
- **Recommendation:** invitation by an authorised role, activation by the invitee, assignment of roles by a second authorised person for sensitive roles (owner, accountant).
- **I need from you:** confirm that M-06 belongs to 1C, or move it.

### M-07 Member login method and OTP provider
- **Question:** phone OTP, email, or both, and which provider.
- **Blocks:** 1C-1 member authentication.
- **Recommendation:** build the login flow against a sender interface (`OtpSender`) with a test implementation, and choose the real provider later. Phone as the primary identifier for members (E.164 stored), email optional; staff use email, password and MFA. Provider choice and sender registration belong with M-23 (1E) and depend on the first tenant's country (**U-08, still open**).
- **I need from you:** U-08 (first tenant's country), and whether members must be able to log in without a phone number.

### M-10 One Person across lead, member and employee
- **Question:** may one human be a lead, then a member, then an employee, and how are duplicates merged.
- **Blocks:** 1C-4, and the data model of D04, D05, D14, D18.
- **Recommendation:** one `Person` row per tenant owned by D05, with role-specific records pointing to it (already proposed in the ownership matrix). No automatic merge. Duplicate detection by normalised phone number, unique per tenant; merge is a manual action by an authorised role, audited, and reversible only by a new audited action. No identity is shared across tenants (a person in two tenants is two rows), which keeps the isolation model simple and is the safer privacy choice. Consent is recorded per person and purpose.
- **I need from you:** approve or reject "one Person, no cross-tenant identity".
- **Implementation status (2026-12-01):** built and submitted, not accepted: Person, merge and unmerge workflows (three people each), relationship registry, consent records (consent stays with the original Person). **Deferred, not built:** the User to Person link and the versioned consent-purpose catalogue (neither is a formal 1C-4 requirement; see "Scope reconciliation" in `docs/phase-1b/ACCEPTANCE-GATE.md`). Owner 2026-12-01 22:34: both deferred to their own doses, never to be described as built; "consent tables" in the 1C-4 row means the tables only, not a finished purpose catalogue. Merge/unmerge are not production-enabled until F-5 is closed.

### M-22 File and photo storage
- **Question:** which storage provider, size limits, and access model.
- **Blocks:** 1C-7 and anything that stores photos or documents.
- **Recommendation:** an S3-compatible object-storage interface; keys prefixed by tenant; metadata in D02 under RLS; access by short-lived signed URL issued after a permission check; type allowlist and size limits set per file kind (a starting point: photos 5 MB, documents 10 MB; you confirm). Provider options, not a choice: an S3-compatible service from a cloud provider, or storage bundled with a platform you already use. I have not compared prices or regions and will not choose without your constraints (budget, country, data-residency).
- **I need from you:** provider preference or constraints, and the size limits.

## 3. How the open gate affects Phase 1C

- Anything in 1C that touches tenant context, pooling or Prisma connection handling is built **provisionally** until the gate closes (rule in `ACCEPTANCE-GATE.md`). 1C-1 (sessions) and 1C-2 (permission checks) sit directly on `withTenant`.
- **R-05 (new):** the retry and error-mapping policy for deadlocks, serialization failures and lost connections is undefined. Findings so far: a deadlock arrives from Prisma 6.19.3 as an unknown-request error without a code (not `P2034`); a killed connection arrives as `P1017`; an expired interactive transaction as `P2028`. I recommend defining that policy and its tests as the **first deliverable of 1C**, because every later module will call `withTenant`. That is a change to the approved plan (a new dose), so it is your decision.
- PG-05 (migration mechanism, `prisma migrate diff`, unmodelled-object list) is still not run. Every 1C table adds RLS policies and constraints that Prisma cannot model, so R-04 grows with each dose. I recommend running PG-05 before the first 1C migration.

## 4. What I need to start

1. Your answers to M-04, M-05, M-06, M-07, M-10, M-22 (or "use your recommendation" per item; I will record each as a decision with its date).
2. U-08 (first tenant's country), needed for M-07 and before Phase 1D.
3. Your decision on the two plan changes in section 3 (R-05 policy as a first dose; PG-05 before the first migration).
4. The explicit instruction: **"Proceed to Phase 1C"**.

Until then: no 1C code, no 1C migrations, no 1C tables.
