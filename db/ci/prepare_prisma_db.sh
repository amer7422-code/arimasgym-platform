#!/usr/bin/env bash
# Fresh database for the Prisma Client integration tests: migrated over the DIRECT connection, plus the test login role.
set -euo pipefail
cd "$(dirname "$0")/.."
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGPASSWORD=postgres
DB=gym_prisma
psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" -c "CREATE DATABASE $DB"
PGDATABASE=$DB ./migrate.sh
PGDATABASE=$DB psql -v ON_ERROR_STOP=1 -q -f ci/login_role.sql
# role-level connection safety settings (db/ops/app_role_settings.sql); CI uses a short idle timeout so a test can reach it
psql -v ON_ERROR_STOP=1 -q -d "$DB" -v app_role=gym_app -v idle_tx=8s -f ops/app_role_settings.sql
psql -qAt -d "$DB" -c "SELECT rolname, rolsuper, rolbypassrls FROM pg_roles WHERE rolname = 'gym_app'"
