# ADR-29: Migration mechanism and schema-consistency verification

Status: ACCEPTED (decision of the project owner, 2026-11-30). Implementation of the checks: DONE in CI as `db/ci/pg05_checks.sh` (run 46526276738); results and open points are in ACCEPTANCE-GATE.md under PG-05.
Relates to: ADR-28 (Prisma mirrors, never migrates), R-04 (Prisma/SQL drift), gate item PG-05.

## Context
RLS policies, triggers, CHECK constraints, grants and roles cannot be expressed in Prisma's schema language. The database is therefore defined by ordered SQL files run by `db/migrate.sh`. Prisma holds a mirror of the table shapes it needs for typed queries.

## Decision
1. **SQL migration files are the single source of truth.** Prisma does not own, generate or apply migrations. This confirms ADR-28.
2. **PG-05 tests the migration mechanism and schema consistency. It does not require Prisma to execute migrations.**
3. **Migration execution** (`db/migrate.sh`) is tested over the migration connection (`DIRECT_URL`, direct to PostgreSQL, migrator role). Running migrations through the pooler is shown to fail or is documented as unsupported.
4. **Drift detection** uses `prisma migrate diff` (and, where useful, `prisma db pull`) between the migrated database and `prisma/schema.prisma`. The procedure is documented and runs in CI.
5. **Unmodelled objects are listed explicitly** (RLS policies, triggers, CHECKs, grants, roles, functions) and covered by the SQL structure tests (S01–S07), not by Prisma. The list is part of the check output so an unlisted difference fails the check.
6. **`directUrl`** exists to separate the migration/introspection connection from the pooled runtime connection. Its purpose is documented in `prisma/schema.prisma` and `CONVENTIONS.md`. **Adding it is not evidence that the connection layer works**; it is an untested configuration until PG-01, PG-02 and PG-05 pass.

## Consequences
- PG-05 pass criteria (replaces the open decision in the gate):
  a. `db/migrate.sh` applies all migrations to an empty database over `DIRECT_URL`, and is idempotent on re-run.
  b. Attempting the same through the pooled URL is refused or documented as unsupported, with evidence.
  c. `prisma migrate diff` reports no drift for modelled objects; any difference fails CI.
  d. The unmodelled-object list is generated or checked, and every entry is covered by a named SQL test.
  e. Shadow-database requirement for the diff is stated (which database, which role, how created).
- R-04 stays open until (c) and (d) have run. Structural tests alone reduce it but do not close it.
- Cost: two sources of table shape (SQL and Prisma) must be kept aligned by the CI drift check instead of by tooling.

## Rejected alternative
Changing to Prisma-owned migrations would force RLS, triggers, grants and CHECKs into hand-edited migration files that Prisma regenerates around, and would put the security layer under a tool that cannot verify it.

## Not claimed
This ADR records a decision and criteria. Results are in ACCEPTANCE-GATE.md (PG-05); acceptance by the project owner is pending.
