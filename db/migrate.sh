#!/usr/bin/env bash
# Applies db/migrations/*.sql in order, one transaction per file, tracked in public.schema_migrations.
# Connection comes from the standard PG* environment variables. Run as a role that may SET ROLE app_migrator.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/migrations"

psql -v ON_ERROR_STOP=1 -qAt -c "CREATE TABLE IF NOT EXISTS public.schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())"

for f in "$dir"/*.sql; do
  n="$(basename "$f")"
  seen="$(psql -v ON_ERROR_STOP=1 -qAt -c "SELECT 1 FROM public.schema_migrations WHERE name = '$n'")"
  if [ -n "$seen" ]; then echo "skip  $n"; continue; fi
  psql -v ON_ERROR_STOP=1 -q -1 -f "$f"
  psql -v ON_ERROR_STOP=1 -qAt -c "INSERT INTO public.schema_migrations (name) VALUES ('$n')"
  echo "apply $n"
done
