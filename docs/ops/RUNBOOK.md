# Runbook (deployment and operations steps)

Status: started 2026-12-01 with one step. Steps are added when a phase creates a deployment obligation.
Nothing here is proven by a production run; each step says what evidence exists.

## R-01 Role-level connection settings for every application login role

**When:** once for **each** login role the application or PgBouncer uses to connect (for example the role named in `DATABASE_URL`), at first deployment, whenever a login role is created or renamed, and after restoring a database from a dump that does not carry role settings.

**Why:** `ALTER ROLE ... SET` is not inherited through membership of `app_runtime`. A login role without its own call runs with the server defaults (no idle-in-transaction timeout). The gate item is PG-07; follow-up F-3.

**Command** (run with a role allowed to alter the login role, connected to the target database; never paste connection strings into tickets or chat):

    psql -v ON_ERROR_STOP=1 -d "$ADMIN_DB" -v app_role=<login_role> -f db/ops/app_role_settings.sql

Defaults: `idle_in_transaction_session_timeout=60s`, `tcp_keepalives_idle=60`, `tcp_keepalives_interval=10`, `tcp_keepalives_count=6`. Override with `-v idle_tx=... -v ka_idle=... -v ka_interval=... -v ka_count=...`. The defaults are the author's choice, not measured against a real workload.

**Check:** open a **new** session as the login role and run `SHOW idle_in_transaction_session_timeout;`. A session that was already open keeps the old value. Do not reuse a pooled connection that PgBouncer opened before the change; reload or restart PgBouncer's server connections.

**Evidence that exists:** CI (`db/ci/prepare_prisma_db.sh` applies the script to the test login role `gym_app` with `idle_tx=8s`) shows the four settings in a fresh session and an idle transaction ended with `P1017` and no committed row, in direct, pool 1 and pool 2 modes.

**Not shown:** the effect of the TCP keepalive values on a half-open connection (needs a silent network partition; follow-up F-1); the 60 s value under real load; that every production login role was configured (nothing enforces it; follow-up F-3).
