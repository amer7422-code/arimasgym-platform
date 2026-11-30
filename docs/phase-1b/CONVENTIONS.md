# Phase 1B Conventions (dose 1B-2)

Enforced by the tests in `db/tests/` where marked **[test]**; the rest are review rules.

## Database
1. One PostgreSQL schema per domain family; Phase 1B has `core` (D02 + kernel). Later: `memberships`, `finance`, ... and `clinic` (separate role).
2. Every tenant-owned table has `tenant_id uuid NOT NULL REFERENCES core.tenants(id)`. **[test S01–S03]**
3. RLS is enabled, **forced**, and given policies in the **same migration** that creates the table. **[test S01, S02]**
4. Foreign keys between tenant-owned tables are composite on `(tenant_id, id)`; the target declares `UNIQUE (tenant_id, id)`. **[test S04]**
5. Primary keys: `uuid DEFAULT core.uuid_v7()` (time-ordered). **[test K01]**
6. Timestamps `timestamptz` UTC; business dates are `date` in branch-local time. **[test S07]**
7. Money: `NUMERIC` + currency column; no floating point. **[test S06]** (money tables arrive in 1D)
8. Booleans/enums as `text` + `CHECK (... IN (...))` with `UPPER_SNAKE` values (easier to evolve than PG enums).
9. No `SECURITY DEFINER` functions. **[test S05]**
10. Append-only tables (audit, later the ledger) are protected by privileges **and** triggers. **[test K05]**
11. Soft delete via `deleted_at`; hard delete only for expiring technical data (idempotency keys).
12. Names: tables plural `snake_case`; constraint/index names descriptive; policy names `tenant_isolation` / `platform_admin_all`.

## Access path
13. The application connects as a login role that is a member of `app_runtime` only. Never as owner, never as superuser.
14. Every request that touches tenant data runs inside one transaction that begins with `core.set_tenant(<uuid>)` (`withTenant` in `src/db/tenant-context.ts`). Never `SET` (session) and never `set_config(..., false)`.
15. The tenant id comes from the authenticated principal. It is never read from request input.
16. Background jobs set a tenant explicitly per unit of work; the outbox relay is the only cross-tenant job and uses `app_relay`.
17. `platform_admin` is a separate connection/credential, used only by platform operations, and each use writes an `audit_log` row.

## Migrations
18. Plain SQL files `NNNN_name.sql`, forward-only, one transaction each, run as `app_migrator` via `db/migrate.sh`.
19. A migration that creates a tenant table must pass `db/tests/40_structure.sql` before merge.
20. Prisma mirrors tables for typed queries; it never migrates. Raw SQL is the source of truth.

## Events
21. Event types are `domain.entity.verb_past`, registered in `core.domain_event_registry` with an owner domain `D01..D24`. **[test K06e]**
22. Producers write to `core.outbox_messages` in the business transaction; consumers record `(consumer, event_id)` in `core.inbox_messages` and skip duplicates. **[test K03]**
