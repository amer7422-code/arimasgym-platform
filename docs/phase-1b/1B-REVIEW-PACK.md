# Phase 1B Review Pack (dose 1B-9)

> **Approval status: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING**
> The tests below passed on **direct PostgreSQL at SQL level**. That is **not** a claim of compatibility with Prisma or PgBouncer. The connection and multi-tenant security layer is **not approved** until gate items PG-01..PG-07 pass: see `ACCEPTANCE-GATE.md`. The project owner's instruction is quoted verbatim in `docs/PROJECT-LOG.md`.

Scope: foundation only. Schema `core` (Tenant, Branch, sequences, outbox/inbox/idempotency kernel, audit log, event registry), roles and grants, RLS framework, isolation tests. **No domain tables beyond D02 and no application features.**

## 0. How Phase 1B was authorized
You replied "execute what you recommend" to the Phase 1A package. I took that as (a) accepting every recommendation in G4 and (b) authorizing Phase 1B. If that was not your intent, stop here and tell me.

Accepted recommendations: U-01 reuse prototype ideas only · U-02 adopt D24 · U-03/CC-01 kernel in D02 and 1B · U-04/CC-02 Employee and Resource cores in 1C · U-05 design for a dedicated DB later, do not build · U-06 franchise out of scope · U-07 round per line · U-09 minimal read-only admin after 1D · U-10 validate in CI · U-11 counsel input, minimum retention · U-12 fail closed for expired/suspended, allow cached-valid · U-13 reception assumed online · U-14 launch slice: Memberships, Access, basic Finance, Reception.
**Still open: U-08 (first tenant's country).** It does not block 1C; it blocks 1D.

## 1. What exists
| Dose | Deliverable | Files |
|---|---|---|
| 1B-1 | CI workflow (PostgreSQL 16 + PgBouncer service) | `.github/workflows/db-ci.yml` |
| 1B-2 | Conventions | `docs/phase-1b/CONVENTIONS.md`, `0002_core_helpers.sql` (uuid v7, helpers) |
| 1B-3 | Roles and least-privilege grants | `0001_roles.sql`, `0005_core_grants.sql` |
| 1B-4 | Tenant, Branch, per-tenant sequences | `0003_core_tenant_branch.sql` |
| 1B-5 | RLS framework, `set_tenant`, TS wrapper | `0002`, `0003`, `src/db/tenant-context.ts` |
| 1B-6 | Outbox, Inbox, Idempotency, event registry (14 events seeded) | `0004_core_kernel.sql` |
| 1B-7 | Append-only audit log | `0004_core_kernel.sql` |
| 1B-8 | Auto-iterating structural guard | `db/tests/40_structure.sql` |
| — | Prisma mirror (unvalidated) | `prisma/schema.prisma` |

## 2. What was actually executed (and the results)
Environment: throwaway PostgreSQL **16.15** cluster in this sandbox, run as superuser with roles switched per test.

| Check | Result |
|---|---|
| 5 migrations applied from empty database | OK |
| SQL assertions (isolation 16 groups, privileges, kernel, structure, concurrency) | **78 passed, 0 failed** |
| Concurrency: 16 clients × 200 transactions on one tenant series | 3200/3200 committed, numbers exactly 1..3200, no duplicates, no gaps (~2,100 tps) |
| Mutation check 1: `DISABLE ROW LEVEL SECURITY` on `branches` | isolation test I01 **failed** as it should |
| Mutation check 2: new table with `tenant_id` and no RLS | structural test S01 **failed** as it should |
| `withTenant` wrapper unit tests (fake client) | 4/4 passed; `tsc --strict` clean |
| Domain DAG check (from Phase 1A) | still acyclic |

Reproduce: `db/run_tests.sh` (needs `psql`, `pgbench`, a PostgreSQL 16 server; defaults to socket `/tmp`, port 5433).

## 3. What was NOT verified (do not rely on these yet)
| Item | Why | Where it gets verified |
|---|---|---|
| **Behaviour behind PgBouncer** (transaction pooling) | PgBouncer not installed, network off | `db-ci.yml` step "THROUGH PgBouncer"; the workflow itself has never run |
| What *was* shown: transaction-local context does not survive COMMIT/ROLLBACK on a **reused single connection** (I03, I04, I16) | This is the property pooling depends on, but it is not a pooler test | — |
| **Prisma**: `prisma validate`, multiSchema support, typing of `withTenant` against the real client, interactive-transaction behaviour | Prisma not installed | CI step "Prisma schema validates" |
| Login-role setup (`LOGIN` + password, membership in `app_runtime`) | Deployment-specific secret handling | Deployment dose |
| Performance at scale, query plans, partitioning | Only a small fixture | 1F-8 |
| Backup/restore | Not built | 1F-8 (needs M-26) |
| CI workflow syntax and image options (`edoburu/pgbouncer`) | Never executed | First CI run |

## 4. Design points to review
1. **`set_tenant` is callable by the runtime.** RLS here is defense in depth, not a boundary against code that can run arbitrary SQL: such code could call `set_tenant` with another id. The protection is that tenant ids come only from the authenticated principal, all access goes through `withTenant`, and the runtime cannot alter policies or assume other roles (P03). SQL injection remains an application-layer risk.
2. **Superuser-run tests.** Roles are exercised with `SET LOCAL ROLE`. The one place that mattered (can the runtime assume other roles) uses `SET LOCAL SESSION AUTHORIZATION`, after my first version of that test proved nothing. A real login role is not yet exercised.
3. **Sequences are gap-free and serialize per series** (row lock). Right for invoice numbers; wrong for high-volume counters. Throughput was ~2,100 tps on one series locally, which is ample for invoicing but not a general-purpose counter.
4. **`audit_log` immutability** is enforced by trigger even for the owner and superuser; deliberately disabling the trigger is still possible for a superuser. Real tamper-evidence (hash chaining or external log shipping) is not built.
5. **Soft delete** columns exist, but no policy yet hides soft-deleted rows; that belongs to the domain services.
6. **`updated_at`** is maintained by trigger, not by Prisma `@updatedAt`.

## 5. Additional ADRs (proposed, extending E)
- **ADR-25** Outbox relay uses a dedicated cross-tenant role `app_relay` with column-limited UPDATE (delivery bookkeeping only), instead of looping tenant contexts or granting broader rights.
- **ADR-26** Per-tenant numbering via counter row updated in the caller's transaction (gap-free, serialized per series).
- **ADR-27** Tests switch roles with `SET LOCAL` only, so the suite is valid under transaction pooling.
- **ADR-28** Prisma mirrors tables but never migrates; raw SQL is the source of truth.
- **ADR-29** (accepted 2026-11-30) PG-05 verifies the SQL migration mechanism (`db/migrate.sh` over `DIRECT_URL`) and Prisma/SQL consistency (`prisma migrate diff`, explicit unmodelled-object list). `directUrl` is documented, not treated as proof. See `ADR-29-migration-verification.md`.

## 6. Residual risks carried forward
R-02 (PgBouncer) stays **open** until the CI step has run. R-04 (Prisma/SQL drift) is reduced by the structural tests but not closed until Prisma validates. R-22 (validation environment) is **partly mitigated**: PostgreSQL is available here, Prisma and PgBouncer are not.

## 7. Needed before Phase 1C
- Your approval of this pack and **explicit authorization: Proceed to Phase 1C.**
- M-04 (multi-branch membership rights), M-05 (first role catalog), M-07 (member login method), M-10 (one Person across lead/member/employee), M-22 (file storage).
- A decision on where the CI will run (a GitHub repository, so the workflow can execute; this also unblocks the earlier open item of getting the code into GitHub).
- U-08 before 1D.

## 8. Independent acceptance gate (added at the project owner's instruction)
Seven separate verification items, PG-01..PG-07, cover: Prisma on direct PostgreSQL; Prisma through PgBouncer in transaction pooling; tenant isolation with transaction-local settings; no context leakage on reused connections; Prisma migrations over a suitable connection; concurrency, transactions and rollback; connection loss and reconnection.

| Item | Status |
|---|---|
| PG-01 Prisma on direct PostgreSQL | EVIDENCE SUBMITTED, owner acceptance pending (CI run 46521414608) |
| PG-02 Prisma through PgBouncer (transaction pooling) | EVIDENCE SUBMITTED, owner acceptance pending (PgBouncer 1.22.0, pool 1 and 2) |
| PG-03 Isolation with transaction-local settings | EVIDENCE SUBMITTED, owner acceptance pending (Prisma direct and pooled, autocommit negative test, static check) |
| PG-04 No leakage on reused connections | EVIDENCE SUBMITTED, owner acceptance pending (1,200 transactions, 4 tenants, 0 leaks) |
| PG-05 Migration mechanism and schema consistency | PENDING (decision taken: option a, ADR-29; checks not yet run) |
| PG-06 Concurrency, transactions, rollback | PARTIAL (retry policy for deadlock / serialization failure undefined; 40001 untested) |
| PG-07 Connection loss and reconnection | PARTIAL (faults injected and passed; commit-time network drop and error-mapping policy open) |

Phase 1B was not re-executed for this. Work that does not depend on the gate may continue; tenant-context, pooling and Prisma connection code stays provisional until the gate closes.
