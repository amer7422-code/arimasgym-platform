-- Deployment script (not a migration). Role-level connection safety settings for the application LOGIN role.
-- Why not a migration: login roles differ per environment, and ALTER ROLE ... SET on a role is NOT inherited
-- through membership of app_runtime, so every login role needs its own call.
-- Why role level and not SET LOCAL: it applies to every session of the role from login, including the server
-- connections PgBouncer opens by itself.
--   psql -v app_role=gym_app [-v idle_tx=60s] [-v ka_idle=60] [-v ka_interval=10] [-v ka_count=6] -f db/ops/app_role_settings.sql
-- Defaults are production-leaning (60 s idle in transaction). CI passes a shorter idle_tx so a test can reach it.
-- tcp_keepalives_*: only the server's side of a client socket is affected (the PgBouncer-to-PostgreSQL leg when pooled);
-- whether it recovers a half-open connection is not shown by any test here (it needs a silent network partition).
\set ON_ERROR_STOP on
\if :{?app_role} \else \echo 'usage: psql -v app_role=<login role> -f app_role_settings.sql' \quit \endif
\if :{?idle_tx}     \else \set idle_tx 60s \endif
\if :{?ka_idle}     \else \set ka_idle 60 \endif
\if :{?ka_interval} \else \set ka_interval 10 \endif
\if :{?ka_count}    \else \set ka_count 6 \endif

SELECT format('ALTER ROLE %I SET idle_in_transaction_session_timeout = %L', :'app_role', :'idle_tx') \gexec
SELECT format('ALTER ROLE %I SET tcp_keepalives_idle = %L',     :'app_role', :'ka_idle')     \gexec
SELECT format('ALTER ROLE %I SET tcp_keepalives_interval = %L', :'app_role', :'ka_interval') \gexec
SELECT format('ALTER ROLE %I SET tcp_keepalives_count = %L',    :'app_role', :'ka_count')    \gexec
