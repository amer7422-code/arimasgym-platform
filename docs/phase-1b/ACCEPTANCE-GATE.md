# Phase 1B Acceptance Gate: Connection and Multi-Tenant Security Verification

## Current approval status

> **PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING**

| Component | Status | Basis |
|---|---|---|
| Database baseline (schema, roles, grants, RLS, kernel, audit, numbering) | **Verified on direct PostgreSQL 16.15, at SQL level** | 78 assertions + concurrency run + 2 mutation checks (see 1B-REVIEW-PACK §2) |
| Connection layer and multi-tenant security as used by the application (Prisma, PgBouncer) | **NOT APPROVED. Pending PG-01..PG-07** | Prisma and PgBouncer have never been run against this schema |

**Rule.** Final approval of the connection and multi-tenant security layer is withheld until **every** item PG-01..PG-07 below is PASSED with evidence attached. A PARTIAL item counts as pending. A pass on direct PostgreSQL must never be reported as compatibility with Prisma or PgBouncer.

Work that does not depend on this gate may continue (domain tables, business rules, documents). Anything that touches tenant context, pooling, or Prisma connection handling is built **provisionally** and is not accepted until the gate passes.

## Items

Legend: **PENDING** not run · **PARTIAL** the SQL-level property was run on direct PostgreSQL only · **PASSED** needs the evidence listed.

### PG-01 Prisma against PostgreSQL directly: PENDING
- Run the real Prisma Client (pinned version) against `DIRECT_URL` with the app role.
- Pass criteria: `prisma validate` and `generate` succeed with `multiSchema`; round trips for `uuid` defaults (`dbgenerated`), `Json`, `BigInt`, `Char(3)`, `Timestamptz`; `withTenant` typed against the real `PrismaClient`; inside one interactive transaction `core.set_tenant` and the following queries run on the **same backend** (compare `pg_backend_pid()` across statements); tenant A cannot read or write tenant B through Prisma.
- Evidence: CI log, Prisma and Node versions.

### PG-02 Prisma against PgBouncer in transaction pooling mode: PENDING
- Same suite as PG-01 through PgBouncer with `pool_mode = transaction`, and a **small** server pool (1–2) with many clients so connections are genuinely shared.
- Pass criteria: all PG-01 results identical; Prisma works with the pooler settings it requires (for example `pgbouncer=true` on the URL, no session-level features); interactive transactions stay on one server connection for their whole duration; no prepared-statement errors.
- Evidence: PgBouncer version and full config (pool mode, pool size, `server_reset_query`, `ignore_startup_parameters`), CI log.

### PG-03 Tenant isolation using transaction-local settings (SET LOCAL semantics): PARTIAL
- Done (direct PostgreSQL, SQL level): isolation tests I01–I16 using `set_config(..., true)` (via `core.set_tenant`) and `SET LOCAL ROLE`.
- Pending: the same through Prisma (PG-01) and through PgBouncer (PG-02). Also a **negative** test: setting the tenant in autocommit (outside a transaction) then querying must **not** retain context under the pooler; and a static check that no code uses session-level `SET app.tenant_id` or `set_config(..., false)`.
- Evidence: CI log plus the lint/grep result.

### PG-04 No tenant-context leakage across reused connections: PARTIAL
- Done (direct PostgreSQL, one connection reused sequentially): I03, I04, I16.
- Pending: stress through PgBouncer: many concurrent clients across several tenants sharing a few server connections; every transaction asserts (a) the setting is empty at its start, (b) it sees zero foreign rows. Include transactions that **error**, **roll back**, and **hit `statement_timeout`**, followed by another tenant's transaction on the same server connection.
- Pass criteria: zero leaks over a stated iteration count (record the count).
- Evidence: CI log with iteration counts.

### PG-05 Migration mechanism and schema consistency: PENDING
- **Decision taken (2026-11-30, project owner): option (a).** SQL files stay the source of truth; Prisma stays a mirror (ADR-28, ADR-29). PG-05 tests the migration mechanism and schema consistency. It does **not** require Prisma to execute migrations.
- Pass criteria:
  1. `db/migrate.sh` applies all migrations to an empty database over `DIRECT_URL` and is idempotent on re-run.
  2. The same attempt through the pooled URL is refused, or documented as unsupported, with evidence.
  3. `prisma migrate diff` (and `db pull` where useful) reports no drift for modelled objects; any difference fails CI.
  4. Unmodelled objects (RLS policies, triggers, CHECKs, grants, roles, functions) are listed explicitly, and each entry is covered by a named SQL test.
  5. Shadow-database requirement for the diff is stated (which database, which role, how created).
- `directUrl` is documented as the migration/introspection connection. Its presence in `schema.prisma` is **not** evidence that the connection works.
- Evidence: CI log with Prisma version, the drift output, the unmodelled-object list, ADR-29.
- Related risk: R-04 (Prisma/SQL drift) stays open until criteria 3 and 4 have run.

### PG-06 Concurrency, transactions and rollback through Prisma: PARTIAL
- Done (direct PostgreSQL, SQL level): 3,200 concurrent numbering transactions exactly 1..3200; rollback reuses the number (K02e).
- Pending: through Prisma interactive transactions and through PgBouncer: concurrent numbering without duplicates or gaps; rollback leaves no outbox/audit/inbox residue; transaction timeouts; deadlock and serialization-failure retry behaviour defined and tested; sequential batch `$transaction([...])` atomicity.
- Evidence: CI log.

### PG-07 Connection loss and reconnection: PENDING
- Scenarios: backend terminated mid-transaction (`pg_terminate_backend`); PgBouncer restart and pause/resume; PostgreSQL restart; network drop during commit.
- Pass criteria: the error surfaces to the caller (no silent success); no partial commit; a new connection starts with **no** tenant context; reconnection works without restarting the app; a retried operation with the same idempotency key is applied at most once; Prisma connection error codes handled.
- Evidence: CI log, description of the fault-injection method.

## Evidence rules
1. Each PASSED item links to a CI run (or an equivalent recorded run) with tool versions.
2. "Not run" and "not applicable" are different; this document uses only the first.
3. If any item fails, the finding is recorded in the risk register and this status line stays as is.

## Open risks tied to this gate
- **R-02** (PgBouncer breaks tenant context): open until PG-02, PG-03, PG-04 and PG-07 pass.
- **R-04** (Prisma/SQL drift): open until PG-05 criteria 3 and 4 pass.
- The 16-client, 3,200-transaction numbering run proves sequence behaviour on direct PostgreSQL only. It says nothing about application behaviour through PgBouncer (PG-06 stays PARTIAL).

## Decisions recorded against this gate
| Date | Decision | Effect |
|---|---|---|
| 2026-11-30 | PG-05 option (a): SQL migrations stay the source of truth, Prisma mirrors; verification by `db/migrate.sh` over `DIRECT_URL` plus `prisma migrate diff`. ADR-29. | PG-05 criteria fixed. Status of every item unchanged. |

## Prerequisites before Phase 1C may start (none satisfied yet; explicit authorization also required)
M-04 branch-crossing membership rights · M-05 initial role catalogue · M-07 member login method · M-10 shared Person identity (lead / member / employee) · M-22 file storage · the GitHub repository that will run CI. U-08 (first tenant's country) is needed before Phase 1D, not 1C. Completing review of this file is not an authorization to start Phase 1C.

## When the gate can close
Only when PG-01..PG-07 are all PASSED may the status line change to: **PHASE 1B — VERIFIED (DATABASE BASELINE AND CONNECTION-POOL COMPATIBILITY)**, and R-02 closed. The change needs your explicit approval.
