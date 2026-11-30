#!/usr/bin/env bash
# CI helper (gate items PG-02/PG-04): a real PgBouncer in transaction pooling mode in front of the PostgreSQL service.
#   pgbouncer.sh start <pool_size>   write config, start, wait until the admin console answers
#   pgbouncer.sh stop
# The package version is whatever `apt` gives on the pinned runner image (ubuntu-24.04); it is printed by `identity`
# in pooler_proof.sh and recorded in every CI log. CI-only credentials; never use these in a real environment.
set -euo pipefail
DIR=/tmp/pgb
PORT=6432
export PGPASSWORD=postgres

stop() {
  if [ -f "$DIR/pgbouncer.pid" ]; then
    kill "$(cat "$DIR/pgbouncer.pid")" 2>/dev/null || true
    sleep 1
  fi
}

case "${1:-}" in
  stop) stop; exit 0 ;;
  start) POOL="${2:?usage: pgbouncer.sh start <pool_size>}" ;;
  *) echo "usage: pgbouncer.sh start <pool_size> | stop" >&2; exit 2 ;;
esac

stop
mkdir -p "$DIR"
cat > "$DIR/userlist.txt" <<'EOF'
"postgres" "postgres"
"gym_app" "gym_app_pw"
EOF
cat > "$DIR/pgbouncer.ini" <<EOF
[databases]
* = host=127.0.0.1 port=5432

[pgbouncer]
listen_addr = *
listen_port = $PORT
unix_socket_dir = $DIR
auth_type = plain
auth_file = $DIR/userlist.txt
admin_users = postgres
stats_users = postgres
pool_mode = transaction
default_pool_size = $POOL
min_pool_size = 0
max_client_conn = 200
ignore_startup_parameters = extra_float_digits
logfile = $DIR/pgbouncer-pool$POOL.log
pidfile = $DIR/pgbouncer.pid
log_connections = 1
log_disconnections = 1
EOF

BIN="$(command -v pgbouncer || echo /usr/sbin/pgbouncer)"
"$BIN" -d "$DIR/pgbouncer.ini"

for _ in $(seq 1 30); do
  if psql -h 127.0.0.1 -p "$PORT" -U postgres -d pgbouncer -Atc "SHOW VERSION" >/dev/null 2>&1; then
    echo "pgbouncer started: pool_size=$POOL pool_mode=transaction port=$PORT"
    exit 0
  fi
  sleep 1
done
echo "pgbouncer did not start" >&2
cat "$DIR/pgbouncer-pool$POOL.log" >&2 || true
exit 1
