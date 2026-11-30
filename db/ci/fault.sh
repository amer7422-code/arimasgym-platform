#!/usr/bin/env bash
# Fault injection for the connection-loss tests (gate item PG-07). CI only.
#   fault.sh pgb-pause              PAUSE the pooled database (returns once all server connections are released)
#   fault.sh pgb-resume             RESUME it
#   fault.sh pgbouncer-restart      kill -9 PgBouncer, then start it again with the same pool size (env POOL)
#   fault.sh postgres-restart       restart the PostgreSQL service container (fast shutdown), wait until it accepts connections
set -euo pipefail
export PGPASSWORD=postgres
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
adm() { psql -h 127.0.0.1 -p 6432 -U postgres -d pgbouncer -qAt "$@"; }

case "${1:-}" in
  pgb-pause)  adm -c "PAUSE gym_prisma" ;;
  pgb-resume) adm -c "RESUME gym_prisma" ;;
  pgbouncer-restart)
    kill -9 "$(cat /tmp/pgb/pgbouncer.pid)"
    sleep 1
    bash "$here/pgbouncer.sh" start "${POOL:?POOL is required}"
    ;;
  postgres-restart)
    cid="$(docker ps -q --filter ancestor=postgres:16 | head -1)"
    [ -n "$cid" ] || { echo "postgres container not found" >&2; exit 1; }
    docker restart "$cid" >/dev/null
    for _ in $(seq 1 60); do
      pg_isready -h 127.0.0.1 -p 5432 -U postgres -q && break
      sleep 1
    done
    pg_isready -h 127.0.0.1 -p 5432 -U postgres
    ;;
  *) echo "usage: fault.sh pgb-pause|pgb-resume|pgbouncer-restart|postgres-restart" >&2; exit 2 ;;
esac
