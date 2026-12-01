# Project Log: arimasgym.com

Decisions and instructions that must survive across sessions. Newest last.

## 2026-11-30 — Phase 1B acceptance condition (instruction from the project owner, verbatim)

> لا تعِد تنفيذ Phase 1B من الصفر، ولا تعتبرها مكتملة من ناحية توافق الاتصال. سجّل بند تحقق مستقلًا ضمن بوابة القبول:
> اختبار Prisma مع PostgreSQL مباشرة.
> اختبار Prisma مع PgBouncer في وضع Transaction Pooling.
> اختبار عزل المستأجرين باستخدام SET LOCAL داخل المعاملة.
> اختبار عدم تسرب سياق المستأجر بين الاتصالات المعاد استخدامها.
> اختبار Prisma Migrations وفق آلية اتصال مناسبة.
> اختبار التزامن والمعاملات وعمليات Rollback.
> اختبار سلوك الاتصالات عند انقطاعها وإعادة الاتصال.
> حالة الاعتماد المقترحة: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING
> يمكنك متابعة العمل على المكونات التي لا تعتمد على هذا التحقق، لكن لا تمنح اعتمادًا نهائيًا لطبقة الاتصال والأمان متعددة المستأجرين قبل اجتياز الاختبارات المذكورة.
> احتفظ بهذا النص في سجل المشروع، وأدرجه في تقرير تسليم Phase 1B حتى لا يتحول الاختبار الناجح على PostgreSQL المباشر إلى ادعاء غير صحيح بالتوافق الكامل مع Prisma وPgBouncer.

**Recorded as:** gate items PG-01..PG-07 in `docs/phase-1b/ACCEPTANCE-GATE.md`. Status: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING.
**Effect:** no final approval of the connection and multi-tenant security layer until PG-01..PG-07 pass with evidence. Phase 1B is not re-executed.

## 2026-11-30 22:31 — Decision on PG-05 (project owner)
- **Adopted option (a)**: SQL files remain the source of truth for migrations; Prisma remains a mirror (ADR-28). ADR-29 records the verification mechanism.
- PG-05 tests the migration mechanism and schema consistency, not Prisma executing migrations: `db/migrate.sh` tested over the migration connection; `prisma migrate diff` for drift under a documented procedure; `directUrl` documented, and adding it is not proof the connection works.
- **Unchanged:** PG-01, PG-02, PG-07 pending; PG-03, PG-04, PG-06 partial (not passed); R-02 open; R-04 not closed. The 16 clients / 3,200 transactions run proves sequence behaviour on direct PostgreSQL only, not application behaviour through PgBouncer.
- Phase 1B is not re-executed. `directUrl` is not a tested change.
- **Phase 1C is not started.** Prerequisites: M-04, M-05, M-07, M-10, M-22, and the GitHub repository for CI, plus explicit authorization. U-08 is needed before 1D. Finishing review of the file is not an authorization to proceed.

## 2026-11-30 — Earlier decisions of this date
- Phase 1A delivered; recommendations U-01..U-14 accepted except U-08 (first tenant's country, still open, blocks Phase 1D).
- Phase 1B baseline built; executed on PostgreSQL 16.15 only (78 SQL assertions, concurrency run, 2 mutation checks, 4 wrapper unit tests). Prisma and PgBouncer not yet run.

## 2026-11-30 — Connection-layer evidence for the acceptance gate (CI runs 46519698497, 46520803317, 46521414608)
- Done in your order: PgBouncer pinned (1.22.0, version asserted in CI) and its identity, config and traffic printed; routing through port 6432 proven with `SHOW STATS`; SQL suite and Prisma tests run at server pool size 1 and 2; Prisma Client integration tests (direct, then through the pooler) including interactive transactions, RLS, tenant context, a 1,200-transaction 4-tenant leak stress, rollback residue, batch transactions, interactive-transaction timeout, a real deadlock; the `got packet 'E'` warning reproduced and explained (see gate O-3); fault injection (PgBouncer PAUSE/RESUME and kill -9, PostgreSQL restart, backend termination) with results in the CI log.
- **Evidence submitted, owner acceptance pending:** PG-01, PG-02, PG-03, PG-04. **Partial:** PG-06 (retry policy undefined), PG-07 (commit-time network drop, error-mapping policy). **Not run:** PG-05 criteria 1-5.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. R-02 and R-04 open. New R-05 (retry and error-mapping policy undefined).
- Findings worth your attention: Prisma 6.19.3 reports a deadlock as an unknown-request error without a code (not P2034); plain queries on a direct connection needed about 14 s to recover after a PostgreSQL restart (cause not investigated); the evidence is for PgBouncer 1.22.0 with plain auth, no TLS, Prisma 6.19.3 only.
- Phase 1C is **not started**. Preparing its requirements document is allowed; starting its execution still needs an explicit "Proceed to Phase 1C".

## 2026-12-01 — PG-05 checks run in CI (run 46526276738)
- Done after your instruction to move to the next step (Phase 1C not started): `db/ci/pg05_checks.sh` covers ADR-29 criteria a-e. Migrations apply and re-run idempotently over the direct connection; `prisma migrate diff` found real drift in the Prisma mirror, which was corrected; two composite foreign keys stay pinned as unmodelled; 97 unmodelled objects are pinned and 96 map to named SQL tests (SQL suite 78 -> 123 assertions).
- **Open points for you:** (1) migrations through PgBouncer were accepted, not refused: direct-only stays a policy, not a proven technical limit; (2) `outbox_pending_idx` has no behavioural test; (3) the object-to-test mapping is mine and needs your review.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING; R-02 and R-04 open; PG-06 and PG-07 partial.

## 2026-12-01 — PG-06 retry policy proposed and tested (run 46528002733)
- You asked me to do what fits without conflicting with later work and move on; Phase 1C needs the exact words "Proceed to Phase 1C" and was not started. I continued gate work: `src/db/retry.ts` (error classification and bounded retry of whole tenant transactions) with unit tests and real-database tests, direct and pool 2 (pool 1 skips the overlap tests by design).
- Findings: a real `40001` under `Serializable` reaches Prisma as `P2034`; the deadlock of O-1 has no code, so classification also reads the SQLSTATE in the message.
- **Open for you:** accept or change the proposed policy (conflicts retried; unknown outcome only when idempotent; duplicates and constraint errors never). R-05 stays open. PG-01..PG-05 acceptance is still waiting for you; nothing was promoted. Status line unchanged.

## 2026-12-01 — Owner acceptance recorded; PG-07 commit-time drop tested (run 46529881453)
- **Your decisions (2026-12-01 00:40), recorded as given:** the retry policy is accepted; PG-01..PG-05 are accepted (PASSED). The three PG-05 points were not decided individually, so they stay as known limits in the gate file (pooled migration not refused; `outbox_pending_idx` without a behavioural test; the object-to-test mapping is mine). PG-06 itself was not explicitly accepted: it is "evidence submitted, acceptance pending". R-02, R-04 and R-05 are **not closed**.
- **PG-07 work:** `src/db/prisma-commit-drop.test.ts` puts a TCP proxy between Prisma and the database (or PgBouncer) and cuts the connection at `COMMIT`: (A) after the server executed it, (B) before it was sent. 6 tests x 3 modes (direct, pool 1, pool 2) pass in run 46529881453; I read the log lines, not only the step status. Findings: both cases give the same error (`P1017`), so the caller cannot tell whether the commit happened; in case A the row was committed; an idempotent retry ends with exactly one row in both cases; a non-idempotent caller is not retried; `idle_in_transaction_session_timeout` (set per transaction) ends an idle transaction with the same `P1017`, nothing committed, same client works again. The first attempt (run 46529569823) failed the strict type-check and was fixed in eccc459.
- **Still open for PG-07:** idle timeout is not set at role level for production login roles (not inherited through `app_runtime`; no migration added); TCP keepalive is not set or tested; O-2 (about 14 s recovery of plain queries after a PostgreSQL restart, direct connection) not investigated. The proxy is a TCP-level model, not a real network partition.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. Phase 1C not started (needs the exact words "Proceed to Phase 1C").

## 2026-12-01 — "Proceed to Phase 1C" received; role-level setting applied; dose 1C-1 built (run 46534592585)
- **Your decisions (00:53), recorded as given:** apply the role-level idle timeout and adopt my recommendations (M-04 scoped role assignments, M-05 platform-defined permission codes with six locked system roles, M-06 invitation flow with a second approver for sensitive roles, M-10 one Person per tenant); first tenant country Sudan with phone OTP through an `OtpSender` interface (U-08/M-07); S3-compatible storage with 5 MB photos and 10 MB documents (M-22). Whether tenants may create their own roles was not settled by that answer; it stays open for 1C-2.
- **Phase 1C is authorized** (the exact words arrived) and runs provisionally with respect to the connection layer, because the 1B gate is still open.
- **PG-07:** role-level settings applied as a deployment script (`db/ops/app_role_settings.sql`, not a migration). CI shows the four settings on a fresh session in all three modes and an idle transaction ended with no per-transaction SET (`P1017`, 0 rows). TCP keepalive is checked by `SHOW` only; its effect is not proven. Every production login role needs its own call (not inherited). PG-07 stays PARTIAL (keepalive effect, O-2).
- **Dose 1C-1 (D01 identity):** migration 0006 with six tables, RLS forced, composite FKs that pin staff-only credentials/MFA and member-only devices, rotating refresh tokens stored as SHA-256 hashes, and `core.rotate_refresh_token` (reuse revokes the session and the revoke commits). SQL suite 123 -> 203 assertions in all three modes; PG-05 inventory 160 lines, 159 mapped to named tests. First CI attempts failed on a Prisma 1:1 relation and on a multi-line CHECK definition that broke the one-line inventory; both fixed.
- **Known limits of 1C-1:** two concurrent refreshes of the same token are treated as reuse (no grace window); the application code (password hashing, token issue, TOTP, OtpSender) does not exist yet; platform-admin principals and MFA recovery codes are not included; the object-to-test mapping is mine.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. R-02, R-04, R-05 open. PG-06 item and PG-07 not promoted.

## 2026-12-01 — Owner decisions after 1C-1: custom roles in V1, follow-ups tracked, 1C-1 accepted provisionally
- **Your decisions (01:26), recorded as given:** tenants may create custom roles in V1 (confined to their own `tenant_id`, bounded by a tenant permission ceiling, checked with branch/department scope on every request); PG-07, O-2 and the per-login-role script call are open follow-ups (F-1..F-3 in the gate file), and the script call is now step R-01 in `docs/ops/RUNBOOK.md`; the 1C-1 outputs are accepted **provisionally**, within their declared limits, until the 1C-9 review pack; start **1C-2 only**.
- **Not changed by this:** status line, PG-06 item, PG-07 (PARTIAL), R-02, R-04, R-05. Being listed as follow-ups closes none of them.

## 2026-12-01 — Dose 1C-2 (D03 authorization) built (run 46550505177)
- **Instruction followed:** "start 1C-2 only" (the 01:26 message, received again at 03:03). Nothing from 1C-3 onward was started.
- **Built:** migration `0007_core_authorization.sql` — `permissions` (global catalogue, 11 codes), `tenant_permissions` (the ceiling, written only by `platform_admin`), `roles` (six locked system roles + tenant custom roles), `role_permissions` (a role can only hold what the tenant ceiling allows; lowering the ceiling removes it), `role_assignments` (TENANT or BRANCHES scope, PENDING -> ACTIVE/REJECTED, ACTIVE -> REVOKED), `role_assignment_branches`, `approval_policies`. `core.has_permission(user, permission, branch)` denies by default: unknown, NULL, disabled/locked/invited/deleted user, member user, archived role, pending/rejected/revoked assignment, wrong or foreign branch, a branch-scoped holder at tenant level, and no tenant context (raises).
- **Sensitive roles (M-06):** owner and accountant, and any custom role flagged sensitive, need three different people (proposer, approver, assignee) and an approval-policy row; no policy means no assignment. The last active whole-tenant owner cannot be revoked.
- **Evidence:** SQL suite 203 -> 347 assertions in all three CI modes; `prisma validate`/`generate` pass; PG-05 passes (inventory 239 lines pinned, 238 mapped to named tests, 1 earlier uncovered). I read the CI log lines, not only the job status.
- **Open points for you:** (1) department scope waits for D18 (1C-5); (2) no first-owner bootstrap yet; (3) a single-owner tenant cannot assign sensitive roles; (4) no no-escalation rule; (5) the database cannot authenticate the actor, so role-change auditing is the application's duty; (6) the 11-code catalogue and the six role permission sets are my proposal; (7) ceiling rows are inserted by `platform_admin` until 1C-3.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. R-02, R-04, R-05 open; PG-06 item and PG-07 not promoted. 1C-2 is submitted, not accepted.

## 2026-12-01 03:29 — Owner review of 1C-2: outputs approved, V1 decisions (recorded as given)
- **1C-2 outputs approved** by the owner (review points 1-6). This approves the dose as a V1 baseline; it promotes no gate item.
- **Department scope:** only TENANT and BRANCHES until D18 (1C-5).
- **First-owner bootstrap:** recorded as an application/onboarding-layer follow-up (F-4), no migration complexity now.
- **Sensitive roles:** at least two different people. The proposer/executor must differ from the approver; the assignee need not be an independent third person.
- **No privilege escalation:** a user may not grant a role or permission exceeding their current permissions, except explicitly authorised administrative permissions.
- **Catalogue:** the 11 permission codes and the 6 role sets are the V1 baseline; the ceiling is populated in 1C-3; application-layer auditing is the application's duty.
- **Accepted as they stand:** last-owner protection under READ COMMITTED, the column-grant and object-to-test mapping limits; full review in the 1C-9 pack.
- **Instruction:** start **1C-3 only**.

## 2026-12-01 — Dose 1C-3 (D02 subscription) and the 1C-2 amendment built (run 46555162702, commit 9a38d38)
- **Instruction followed:** "start 1C-3 only". Nothing from 1C-4 onward was started.
- **Migration 0008 (amends 1C-2):** `core.role_assignments_guard` now needs two different people for a sensitive role (proposer != approver) and adds the no-escalation check through `core.holds_role_permissions`: the proposer must hold every permission of the role over the whole scope. 0007 was not edited.
- **Migration 0009 (1C-3):** `plans`, `plan_entitlements`, `plan_permissions`, `platform_counters`, `tenant_subscriptions` (plan snapshot, status machine TRIALING/ACTIVE/PAST_DUE/SUSPENDED/CANCELLED, one live subscription per tenant), `tenant_entitlements`, `platform_invoices` (DRAFT -> ISSUED -> PAID or VOID, frozen once issued, own gapless counter `PI-nnnnnnnn`). Functions: `has_entitlement`, `entitlement_limit` (runtime), `apply_subscription`, `issue_platform_invoice`, `next_platform_number` (platform only).
- **Separation (the exit evidence):** the tenant runtime can only READ its own subscription and its entitlement snapshot. It holds no privilege on plans, plan contents, platform invoices or the platform counter, and platform numbers never touch `core.sequence_counters`. Tests SB-01, SB-05, SB-07.
- **Evidence (CI log read, not only the job status):** SQL suite 347 -> 473 assertions in all three modes; `prisma validate` and `generate` pass; PG-05 PASS: 9 migrations applied and re-run skipped, the Prisma diff shows only the 5 pinned entries (so the 7 new models match the SQL), inventory 239 -> 312 lines equals the pinned list, 311 of 312 mapped to named tests (the one uncovered is the earlier `outbox_pending_idx`). Prisma is not installed locally, so CI was the first check of the models; it passed on the first run.
- **My interpretations, to confirm:** (1) I kept "approver != assignee" (stricter than the words of decision 3: nobody approves their own elevation); AZ-11f was changed to the new rule. (2) No list of "explicitly authorised administrative permissions" was given, so the escalation rule has no exception today. (3) The rule restricts assignments only; adding permissions to a custom role through `role.manage` is a separate path and is not covered. (4) PAST_DUE still entitles (grace); SUSPENDED and CANCELLED do not. (5) Applying a plan removes permissions the plan lacks from every role of the tenant (cascade): destructive by design. (6) No `PlatformPayment`, invoice lines or platform tax table: not in the 1C-3 row. (7) `platform_admin` can still type an invoice number of the right shape by hand (a duplicate is refused, a gap is not). (8) The tenant-isolation policy on `platform_invoices` cannot be tested by behaviour, because the runtime has no privilege on it; it is tested for existence only.
- **Application-layer duties (not in the database):** blocking a SUSPENDED tenant, enforcing entitlement limits, first-owner bootstrap (F-4), role-change auditing.
- **Unchanged:** status line PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING. R-02, R-04, R-05 open; PG-06 item and PG-07 not promoted. 1C-3 is submitted, not accepted.
