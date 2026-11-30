# Phase 1B Acceptance Gate: Connection and Multi-Tenant Security Verification

## Current approval status

> **PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING**

| Component | Status | Basis |
|---|---|---|
| Database baseline (schema, roles, grants, RLS, kernel, audit, numbering) | **Verified on direct PostgreSQL 16.15, at SQL level** | 78 assertions + concurrency run + 2 mutation checks (see 1B-REVIEW-PACK §2) |
| Connection layer and multi-tenant security as used by the application (Prisma, PgBouncer) | **NOT APPROVED.** Evidence submitted for PG-01..PG-05 (CI, owner acceptance pending; PG-05 has two open points). PG-06: tests ran, retry policy is a proposal awaiting your acceptance. PG-07 partial | Real Prisma Client 6.19.3 against PostgreSQL 16.16, direct and through PgBouncer 1.22.0 (transaction pooling, server pool 1 and 2). See "Evidence log (runs 2-4)" and the items below |

**Rule.** Final approval of the connection and multi-tenant security layer is withheld until **every** item PG-01..PG-07 below is PASSED with evidence attached. A PARTIAL item counts as pending. A pass on direct PostgreSQL must never be reported as compatibility with Prisma or PgBouncer.

Work that does not depend on this gate may continue (domain tables, business rules, documents). Anything that touches tenant context, pooling, or Prisma connection handling is built **provisionally** and is not accepted until the gate passes.

## Items

Legend: **PENDING** not run · **PARTIAL** part of the criteria ran, part did not · **EVIDENCE SUBMITTED** every listed criterion ran in CI and the log is attached; the item becomes **PASSED** only when the project owner accepts it · **PASSED** accepted with evidence.

The same tests wrote the evidence and were written by the same party that wrote the code under test. That is why items stay at "evidence submitted" until you accept them.

### PG-01 Prisma against PostgreSQL directly: EVIDENCE SUBMITTED (acceptance pending)
- Result (run 46521414608, Prisma 6.19.3, Node v22.23.5): `validate` and `generate` succeed; round trips of `uuid` default (`core.uuid_v7()`), `Json` (nested, non-ASCII), `BigInt` above 2^53 (`9007199254740993`, exact), `Char(3)`, `Timestamptz` (exact to the millisecond); `withTenant` and both test files type-check under `tsc --strict` against the generated client; `pg_backend_pid()` identical across statements of one interactive transaction; tenant A cannot read, insert into, or update tenant B (RLS error on insert, zero rows on update, row unchanged). 13 of 13 tests pass, direct.
- Caveats: the app role is `gym_app`, a plain member of `app_runtime` (not superuser, no BYPASSRLS; asserted in the test). The `multiSchema` preview-feature deprecation warning remains.
- Original criteria:
- Run the real Prisma Client (pinned version) against `DIRECT_URL` with the app role.
- Pass criteria: `prisma validate` and `generate` succeed with `multiSchema`; round trips for `uuid` defaults (`dbgenerated`), `Json`, `BigInt`, `Char(3)`, `Timestamptz`; `withTenant` typed against the real `PrismaClient`; inside one interactive transaction `core.set_tenant` and the following queries run on the **same backend** (compare `pg_backend_pid()` across statements); tenant A cannot read or write tenant B through Prisma.
- Evidence: CI log, Prisma and Node versions.

### PG-02 Prisma against PgBouncer in transaction pooling mode: EVIDENCE SUBMITTED (acceptance pending)
- Result (run 46521414608): PgBouncer **1.22.0** (Ubuntu 24.04 package `1.22.0-1build4`, own instance and config, workflow fails if the version differs). `SHOW CONFIG`: `pool_mode = transaction`, `default_pool_size` 1 then 2, `max_client_conn = 200`, `server_reset_query = DISCARD ALL` with `server_reset_query_always = 0` (so it is **not** applied in transaction mode; nothing here relies on it), `ignore_startup_parameters = extra_float_digits`. Prisma URL carries `pgbouncer=true`. Routing proof: `SHOW STATS` counted 1,377 transactions (pool 1) and 1,370 (pool 2) for database `gym_prisma`, and 3,273 for `gym_test` in the SQL suite.
- Pool 1: 12 of 13 pass, 1 skipped by design (a database deadlock needs two overlapping interactive transactions, impossible on one server connection). Pool 2: 13 of 13. Direct: 13 of 13. Same-backend check under contention: 24 concurrent interactive transactions x 5 samples, 1 backend seen at pool 1, 2 at pool 2, **0** transactions changed backend. No prepared-statement errors observed.
- Caveats: no negative control (a run **without** `pgbouncer=true`) was made, so what the flag changes is not shown here. CI uses `auth_type = plain` and a local PgBouncer; the production auth method, TLS, PgBouncer version and topology are not specified yet.
- Original criteria:
- Same suite as PG-01 through PgBouncer with `pool_mode = transaction`, and a **small** server pool (1–2) with many clients so connections are genuinely shared.
- Pass criteria: all PG-01 results identical; Prisma works with the pooler settings it requires (for example `pgbouncer=true` on the URL, no session-level features); interactive transactions stay on one server connection for their whole duration; no prepared-statement errors.
- Evidence: PgBouncer version and full config (pool mode, pool size, `server_reset_query`, `ignore_startup_parameters`), CI log.

### PG-03 Tenant isolation using transaction-local settings (SET LOCAL semantics): EVIDENCE SUBMITTED (acceptance pending)
- Done: isolation tests I01–I16 (SQL level, direct and through the pooler, 78 assertions each); the isolation test through Prisma direct and through PgBouncer at pool 1 and 2; the **negative** test (tenant set in autocommit on a one-connection client does not survive its statement, and the following read returns zero rows) passes in all three modes; the static check (no `set_config(..., false)` and no session-level `SET app.tenant_id` in `src/` or `db/migrations/`) passes in CI.
- Caveat: the static check is a pattern search. It cannot see code that builds the statement dynamically.
- Evidence: run 46521414608 log.

(original text of the pending part, kept for traceability) the same through Prisma (PG-01) and through PgBouncer (PG-02); a negative autocommit test; a static check.

### PG-04 No tenant-context leakage across reused connections: EVIDENCE SUBMITTED (acceptance pending)
- Done: I03, I04, I16 (SQL level). Stress through Prisma: **1,200 transactions across 4 tenants** with 32 concurrent callers on a client of 8 connections, 300 each of ok / error (`1/0`) / deliberate rollback / `statement_timeout` (`SET LOCAL ... 50ms` then `pg_sleep(2)`). Each transaction asserts (a) the tenant setting is empty and `statement_timeout` is back to its default at start, (b) zero rows of other tenants, (c) its **own** rows are visible (so "zero foreign rows" cannot mean "zero rows"). A clean transaction after the run also starts empty.
- Result: **0 leaks, 0 missing own rows** in direct, pooled pool 1, and pooled pool 2.
- Caveat: tenants are 4 small fixtures; no long-running soak test; no test with a different Prisma client instance per request.
- Evidence: run 46521414608 log (`# stress iterations=1200 tenants=4 ... leaks=0 own_rows_missing=0`).

### PG-05 Migration mechanism and schema consistency: EVIDENCE SUBMITTED (acceptance pending), with two open points
- Result (run 46526276738, commit 6374361, PostgreSQL 16.16, Prisma 6.19.3; script `db/ci/pg05_checks.sh`, summary line `PG05 summary: PASS`):
  1. **Done.** `db/migrate.sh` on an empty database over the direct connection applied 5 of 5 files; the re-run skipped 5 of 5 and the schema dump (`pg_dump -s`, without its random `\restrict` token lines) was identical.
  2. **Not as the criterion was worded.** The same migrations run through PgBouncer (transaction mode, pool 1) were **accepted**, not refused, and gave a schema identical to the direct run. So the evidence does **not** show that pooled migration fails; it shows it worked in this configuration (plain auth, one client, no concurrent sessions). Direct-only remains the **policy** (ADR-29), recorded here as a policy and not as a technical limit. Decision for you: keep it as policy, or add a test that makes the pooled path fail.
  3. **Done, with 2 pinned exceptions.** The first run reported real drift between `prisma/schema.prisma` and the database (default expressions written differently from how PostgreSQL stores them, 5 tenant foreign keys and 2 indexes missing from the mirror, wrong referential actions on the one foreign key it did model). The mirror was corrected (`uuid_v7()` and `(now() + '48:00:00'::interval)` defaults, tenant relations with `NoAction`, the two indexes); `prisma generate`, type checks and all Prisma integration tests still pass. What remains is exactly two statements: the composite foreign keys `(tenant_id, branch_id)` on `audit_log` and `outbox_messages`, which Prisma cannot model because `branch_id` is optional while `tenant_id` is required. They are pinned in `db/ci/prisma-diff-allowed.expected`; any other difference, or the disappearance of these, fails CI.
  4. **Done except one object.** The inventory of objects Prisma cannot model (97 lines: 26 CHECKs, 8 functions, 8 triggers, 16 policies, 8 RLS flags, 26 grant lines, 3 roles, 2 indexes; the pinned file `db/ci/unmodelled-objects.expected` is the authority) is compared with a pinned list on every run. 96 of 97 are mapped to named SQL tests in `db/ci/unmodelled-coverage.map`; the script fails if a mapped test id does not exist. New tests: `45_check_constraints.sql` (each CHECK is violated on purpose and the error must carry that exact constraint name) and `46_platform_admin_and_remaining.sql`. The SQL suite is now **123 assertions** (was 78), passing direct and through the pooler at pool 1 and 2. **Uncovered:** `outbox_pending_idx` (a partial performance index; its definition is pinned, but no behavioural test exists).
  5. **Done.** Shadow database: none is needed for the form used (`prisma migrate diff --from-url <database> --to-schema-datamodel prisma/schema.prisma`); the role needs no CREATE DATABASE right.
- Caveats: which test covers which object is my mapping; CI checks that the test exists, not that the mapping is semantically right, so it needs your review. `prisma db pull` and diff against a migrations directory were not used. The diff compares one schema (`core`) and one Prisma version.
- Effect on R-04: criteria 3 and 4 have now run, so R-04 can be reviewed; it stays **open** until you decide (instruction: nothing closes without your acceptance).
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

### PG-06 Concurrency, transactions and rollback through Prisma: PARTIAL (retry tests ran; policy proposed, not accepted)
- **Added 2026-12-01 (run 46528002733, commit e0a1024, Prisma 6.19.3).** `src/db/retry.ts` classifies errors (`classifyDbError`) and retries a whole tenant transaction (`withTenantRetry`). **Proposed policy** (mine, not yet accepted by you): CONFLICT (`40P01`, `40001`, Prisma `P2034`) is retried up to 4 attempts with jittered backoff, because PostgreSQL rolled the transaction back; UNKNOWN_OUTCOME (`P1017`, `P1001`, `P1002`, `P1008`, `P2024`, `P2028`, connection-closed text) is retried **only** if the caller declares the operation idempotent, because the commit may have happened; DUPLICATE (`P2002`) and CONSTRAINT (`P2003`, RLS `42501`, 23xxx) are never retried.
- Results: 6 mocked unit tests pass. On a real database (direct and pool 2): a real **serialization failure under `Serializable`** aborts exactly one of two transactions, the loser leaves nothing, and Prisma reports it as `PrismaClientKnownRequestError` **code `P2034`** (so `40001` is `P2034`, unlike the deadlock of O-1 which has no code); a **real deadlock retried by `withTenantRetry`**: both callers succeed, exactly one retry (class CONFLICT, victim ran 2 attempts, the other 1), rows consistent; a **duplicate key** is not retried (1 call). At pool 1 the two overlapping-transaction tests are skipped by design (cannot overlap on one server connection); the duplicate test passes.
- Still open: you must accept or change the policy (R-05 stays open); `withTenantRetry` is not used by any business module yet; the 4-attempt budget and delays are my defaults, not measured; no sustained-contention test; UNKNOWN_OUTCOME with `idempotent: true` is covered by the mocked test only, not yet against a real killed connection (the existing fault tests cover the same-key retry separately).
- Done: 3,200 concurrent numbering transactions exactly 1..3200 on direct PostgreSQL **and** through PgBouncer at pool 1 and 2 (`C01a-c` pass, 3,200/3,200 processed each time). Through Prisma, direct and pooled: 100 concurrent callers get exactly 1..100 with no duplicate; rollback leaves no outbox, audit or inbox row and gives the number back; batch `$transaction([...])` rolls back atomically and carries the tenant setting; Prisma interactive-transaction timeout surfaces as `P2028`, rolls back, and the connection stays usable; `statement_timeout` inside a transaction (stress test); a **real deadlock** (two transactions locking two rows in opposite order, direct and pool 2) is detected by PostgreSQL, one side is aborted, the other commits both updates, nothing is half-applied.
- Pending before 2026-12-01 (original text; items 1 and 2 are now answered by the first bullet above, with the policy awaiting your acceptance): (1) a **defined** retry policy for deadlock and serialization failures, then tests of it. Finding: Prisma 6.19.3 reports the deadlock as `PrismaClientUnknownRequestError` with no `code` (the PostgreSQL code `40P01` appears only inside the message text), **not** as `P2034`. Any retry logic must match on that, and the match must be tested after every Prisma upgrade. (2) Serialization failure (`40001`, for example under `Serializable`) was not tested. (3) Deadlock cannot be formed at pool size 1 (skipped there, by design).
- Evidence: run 46521414608 log.

### PG-07 Connection loss and reconnection: PARTIAL
- Done (run 46521414608; fault injection by `db/ci/fault.sh`, one long-lived Prisma client kept across each fault): backend terminated mid-transaction with `pg_terminate_backend` (direct, pool 1, pool 2); **PgBouncer `kill -9` and restart** mid-transaction (pool 1, 2); **PostgreSQL container restart** mid-transaction (direct, pool 1, 2); **PgBouncer `PAUSE` / `RESUME`** (pool 1, 2). Results: the in-flight call fails with `P1017` ("Server has closed the connection"), never succeeds silently; the interrupted transaction committed nothing (0 rows); a new connection starts with **no** tenant setting; the same Prisma client works again without an app restart; a retry with the same idempotency key is applied exactly once after a killed attempt (a duplicate is rejected with `P2002`); numbering continues 1, 2 after the faults. PAUSE: an open transaction finished, and a request issued while paused waited 1,534 ms and returned after RESUME.
- Pending: (1) **network drop during COMMIT** (the case where the client does not know whether the commit happened) was **not** tested; it cannot be timed reliably here. (2) A written policy for how connection errors (`P1017`, `P2028`, unknown errors) are mapped and retried in application code. (3) `idle_in_transaction_session_timeout` and TCP keepalive for the app role are not set or tested. (4) Observation O-2 below.
- Scenarios (original): backend terminated mid-transaction (`pg_terminate_backend`); PgBouncer restart and pause/resume; PostgreSQL restart; network drop during commit.
- Pass criteria: the error surfaces to the caller (no silent success); no partial commit; a new connection starts with **no** tenant context; reconnection works without restarting the app; a retried operation with the same idempotency key is applied at most once; Prisma connection error codes handled.
- Evidence: CI log, description of the fault-injection method.

## Evidence rules
1. Each PASSED item links to a CI run (or an equivalent recorded run) with tool versions.
2. "Not run" and "not applicable" are different; this document uses only the first.
3. If any item fails, the finding is recorded in the risk register and this status line stays as is.

## Evidence log (first CI run)
Run: https://github.com/amer7422-code/arimasgym-platform/actions/runs/46516759440 (commit dc0eb02, runner ubuntu-24.04, 2026-11-30). Two earlier runs failed on workflow setup (runner image without `postgresql-client-16`; `prisma@latest` resolved to 8, which has no `validate`); both were fixed in the workflow, not in the database code.

| What ran | Result | Gate effect |
|---|---|---|
| Domain graph check | 24 domains, 75 edges, acyclic; coverage present in A, B, D | none (1A artefact) |
| SQL suite, direct PostgreSQL (port 5432) | 78 assertions passed, 0 failed | repeats the earlier local result on a clean runner |
| SQL suite with test statements sent through the PgBouncer endpoint (port 6432, `pool_mode = transaction`, `default_pool_size = 5`), migrations applied direct | 78 assertions passed, 0 failed | supporting evidence for PG-03/PG-04 at **SQL level through the pooler**. Clients were `psql`, **not Prisma**. Pool size was 5, not the 1-2 the gate asks for. Does **not** satisfy PG-02 |
| `withTenant` wrapper unit tests (mocked client) | 4 passed, 0 failed | none: a mock proves call order, not behaviour on a real connection |
| `prisma validate`, Prisma 6.19.3, `@prisma/client` 6.19.3 | schema valid; warning: preview feature `multiSchema` is deprecated (can be removed) | satisfies **one** PG-01 criterion (validate). `generate`, round trips, typed `withTenant`, same-backend check and Prisma-side isolation are **not run** |

Not established by that first run (each point below is answered by runs 2-4, see the next section; the list is kept as it was written):
- No Prisma Client query has been executed against the database. **Answered:** runs 2-4.
- The concurrency script result does not appear in the CI log. **Answered:** it is now printed (C01a-c, 3,200/3,200) for direct, pool 1 and pool 2.
- PgBouncer version and proof that port 6432 really used the pooler were not captured. **Answered:** version 1.22.0, `SHOW CONFIG`, and `SHOW STATS` transaction counts are in the log.
- `got packet 'E' from server when not linked`. **Answered:** see O-3.
- `prisma@latest` resolved to a Prisma 8 build whose CLI message says `validate` no longer exists; the project is pinned to major 6 for now. Whether Prisma 7+ also changes how `url`/`directUrl` are configured has **not been checked here** and must be confirmed before any upgrade. The upgrade path is an open decision, not a result.

Status line unchanged: **PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING**.

## Evidence log (runs 2-4)
Runs, all on `main` of `amer7422-code/arimasgym-platform`, workflow `db-ci`, runner `ubuntu-24.04`, all green: 46519698497 (commit 2a37016), 46520803317 (4e2bb3a), **46521414608 (94e060c, the run cited above)**. Run 2 (2a37016) had 10 Prisma tests per mode, 2 tenants and 400 stress iterations, and no fault-injection tests. Run 3 (4e2bb3a) and run 4 (94e060c) have the full set described below (13 tests per mode, 4 tenants, 1,200 iterations, fault injection) with identical results; run 4 only adds the last error and duration of the admin-client recovery (O-2).

Versions in the log: PostgreSQL server 16.16 (Debian image `postgres:16`, service container), `psql`/`pgbench` 16.16, **PgBouncer 1.22.0**, Node v22.23.5, Prisma and `@prisma/client` 6.19.3.

| What ran | Result |
|---|---|
| SQL suite direct, via PgBouncer pool 1, via PgBouncer pool 2 | 78 of 78 assertions each; `C01a-c` pass; pgbench 3,200/3,200 each (2,531 / 1,473 / 2,009 tps, informational only) |
| Pooler proof | `SHOW VERSION` 1.22.0; `SHOW CONFIG` as listed under PG-02; `SHOW STATS` `total_xact_count` 3,273 for `gym_test`, 1,377 and 1,370 for `gym_prisma` |
| Prisma Client integration tests (`src/db/prisma-integration.test.ts`) | direct 13/13; pool 1 12 pass + 1 skip (deadlock impossible, by design); pool 2 13/13 |
| Fault-injection tests (`src/db/prisma-fault.test.ts`) | direct 3 pass + 2 skip (no pooler); pool 1 5/5; pool 2 5/5 |
| Static and type checks | no session-level tenant setting in `src/` or `db/migrations/`; `withTenant` and both test files compile under `tsc --strict` against the generated client; `prisma validate` and `generate` succeed |

## Observations (recorded, not yet decisions)
- **O-1 Deadlock error shape.** Prisma 6.19.3 returns a PostgreSQL deadlock as `PrismaClientUnknownRequestError` with `code` undefined; `40P01` appears only in the message. It is not `P2034`. Retry code must match this and be re-tested on upgrade.
- **O-2 Recovery time of plain queries after a PostgreSQL restart (direct connection only).** The admin client (plain, non-interactive queries) failed with `P1017` for 55 attempts (13,854 ms) before recovering, in two separate runs with the same numbers; the app client's interactive transactions recovered immediately in the same runs, and through PgBouncer the admin client needed 1 attempt. Cause **not investigated**; I do not know whether it is the Prisma connection pool dropping dead connections one at a time. It matters only for code paths that use plain queries on a direct connection; every tenant-scoped path goes through `withTenant` (interactive transaction).
- **O-3 `got packet 'E' from server when not linked` (resolved as a cause, not as a risk).** Reproduced on demand by `db/ci/investigate_packet_e.sh`: with one idle pooled server connection to a database and no client attached, the count of that warning went from 0 to 1 at the moment `DROP DATABASE ... WITH (FORCE)` terminated it. A pooled query after recreating the database succeeded. The log does not print the content of the `E` packet, so the mechanism (PostgreSQL sending an error on a terminated idle server connection) is **inferred from timing**, not read from the packet. In the earlier first run it came from the same drop in `db/run_tests.sh`. Impact seen: none (no client affected, pooler keeps working). Not shown: whether other triggers (PostgreSQL restart, failover) produce it in a harmful way.
- **O-4 Scope of the evidence.** Everything above is for: PgBouncer 1.22.0 with `auth_type = plain`, no TLS, local loopback, PostgreSQL 16.16, Prisma 6.19.3 with the query-engine library, small data, short runs. Not tested: other PgBouncer versions, `scram-sha-256`, TLS, session mode, `pgbouncer=true` removed (negative control), Prisma 7 or later, long soak, network latency.

## Open risks tied to this gate
- **R-02** (PgBouncer breaks tenant context): evidence submitted for the tenant-context part (PG-02, PG-03, PG-04). Stays **open** until PG-07 is complete (commit-time network drop, error-mapping policy) and you accept PG-02..PG-04.
- **R-04** (Prisma/SQL drift): **open**. PG-05 criteria 1-5 have run (run 46526276738): drift was found and corrected in the mirror, 2 composite foreign keys remain pinned as unmodelled, 96 of 97 unmodelled objects map to named tests. Closing R-04 needs your decision.
- **R-05 (new)** Retry and error-mapping policy for deadlocks, serialization failures and lost connections: a policy is now **proposed** and tested for conflicts (see PG-06, run 46528002733); it stays **open** until you accept or change the policy and the lost-connection part is tested for real (PG-07). Needed before any business module relies on `withTenant`.
- The 3,200-transaction numbering run now also covers the pooler at pool 1 and 2 (SQL level). Application-level numbering through Prisma was tested with 100 callers.

## Decisions recorded against this gate
| Date | Decision | Effect |
|---|---|---|
| 2026-11-30 | PG-05 option (a): SQL migrations stay the source of truth, Prisma mirrors; verification by `db/migrate.sh` over `DIRECT_URL` plus `prisma migrate diff`. ADR-29. | PG-05 criteria fixed. Status of every item unchanged. |
| 2026-12-01 | PG-05 checks added to CI (`db/ci/pg05_checks.sh`); Prisma mirror corrected after the first diff; SQL suite grew from 78 to 123 assertions. | PG-05: evidence submitted, two open points (pooled migration was not refused; `outbox_pending_idx` uncovered). Status line unchanged. |
| 2026-12-01 | Retry policy proposed and tested (`src/db/retry.ts`, run 46528002733). Not a decision of yours yet. | PG-06 and R-05 stay open until you accept the policy. Status line unchanged. |
| 2026-11-30 | CI pins PgBouncer by package (`1.22.0` on `ubuntu-24.04`) and fails if the version differs; the base pipeline success is not read as closure of the gate (your instruction). | Evidence for PG-01..PG-04 submitted; PG-05..PG-07 not closed; status line unchanged. |

## Prerequisites before Phase 1C may start (explicit authorization also required)
Open: M-04 branch-crossing membership rights · M-05 initial role catalogue · M-07 member login method · M-10 shared Person identity (lead / member / employee) · M-22 file storage.
Satisfied: the GitHub repository that runs CI (`amer7422-code/arimasgym-platform`, workflow `db-ci`). U-08 (first tenant's country) is needed before Phase 1D, not 1C. Completing review of this file is not an authorization to start Phase 1C.

## When the gate can close
Only when PG-01..PG-07 are all PASSED may the status line change to: **PHASE 1B — VERIFIED (DATABASE BASELINE AND CONNECTION-POOL COMPATIBILITY)**, and R-02 closed. The change needs your explicit approval.
