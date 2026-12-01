#!/usr/bin/env bash
# 52: relationship-registry protection under a REAL LOGIN session (Phase 1C-4 review remediation, item 2).
# The SQL suite runs as a superuser, where SET ROLE proves little. Here a throwaway LOGIN role that is a plain member of
# app_runtime (the same shape as the CI role gym_app) connects over its own connection and tries to change the registry.
# It connects DIRECT to PostgreSQL (${ADMIN_PORT:-$PGPORT}), never through PgBouncer, because the pooler userlist only
# knows postgres and gym_app. RP-ids are referenced by db/ci/unmodelled-coverage.map.
set -euo pipefail
cd "$(dirname "$0")"
DIRECT_PORT="${ADMIN_PORT:-$PGPORT}"
ROLE=gym_registry_probe
PW=probe_pw_throwaway_only
REG=core.person_relationship_registry

adm() { PGPORT="$DIRECT_PORT" psql -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
chk() { adm "SELECT tt.assert($1, '$2')" >/dev/null; }
cleanup() { PGPORT="$DIRECT_PORT" psql -qtAX -c "DROP ROLE IF EXISTS $ROLE" >/dev/null 2>&1 || true; }
trap cleanup EXIT

cleanup
adm "CREATE ROLE $ROLE LOGIN PASSWORD '$PW' NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS INHERIT IN ROLE app_runtime" >/dev/null

# one statement per connection as the login role; prints the SQLSTATE of the failure, or OK when it succeeded
probe() {
  local out
  out=$(PGPORT="$DIRECT_PORT" PGUSER="$ROLE" PGPASSWORD="$PW" psql -qtAX -v VERBOSITY=sqlstate -v ON_ERROR_STOP=1 -c "$1" 2>&1) && { echo OK; return 0; }
  echo "$out" | grep -oE '[0-9A-Z]{5}$' | tail -1
}
sqlstate_is() { chk "'$(probe "$1")' = '$2'" "$3"; }

# ---- RP01: what the login role actually is (the proof is about THIS identity, not about the migration owner)
chk "(SELECT NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole AND NOT rolcreatedb FROM pg_roles WHERE rolname = '$ROLE')" 'RP01a the probe login role is not superuser, not BYPASSRLS, cannot create roles or databases'
chk "(SELECT array_agg(r.rolname::text ORDER BY r.rolname) FROM pg_auth_members m JOIN pg_roles r ON r.oid = m.roleid WHERE m.member = (SELECT oid FROM pg_roles WHERE rolname = '$ROLE')) = ARRAY['app_runtime']" 'RP01b the probe login role is a member of app_runtime only'
chk "'$(PGPORT="$DIRECT_PORT" PGUSER="$ROLE" PGPASSWORD="$PW" psql -qtAX -c 'SELECT current_user || chr(58) || session_user')' = '$ROLE:$ROLE'" 'RP01c the probe connection really runs as the login role'

before=$(adm "SELECT md5(string_agg(t::text, '|' ORDER BY t::text)) FROM $REG t")
acl_before=$(adm "SELECT relacl::text FROM pg_class WHERE oid = '$REG'::regclass")
rows_before=$(adm "SELECT count(*) FROM $REG")

# ---- RP02: direct data changes are refused with insufficient_privilege (42501), not by a constraint
sqlstate_is "INSERT INTO $REG SELECT * FROM $REG LIMIT 1" 42501 'RP02a a real app_runtime login cannot INSERT into the registry'
sqlstate_is "UPDATE $REG SET classification = classification" 42501 'RP02b a real app_runtime login cannot UPDATE the registry'
sqlstate_is "DELETE FROM $REG" 42501 'RP02c a real app_runtime login cannot DELETE from the registry'
sqlstate_is "TRUNCATE $REG" 42501 'RP02d a real app_runtime login cannot TRUNCATE the registry'
sqlstate_is "UPDATE $REG SET classification = 'REPOINTABLE'" 42501 'RP02e reclassifying a relationship to REPOINTABLE is refused'

# ---- RP03: the ways around the table privileges are closed
sqlstate_is "ALTER TABLE $REG DISABLE TRIGGER ALL" 42501 'RP03a the login cannot disable the registry triggers'
sqlstate_is "DROP TRIGGER person_registry_guard ON $REG" 42501 'RP03b the login cannot drop the registry guard trigger'
sqlstate_is "ALTER TABLE $REG DISABLE ROW LEVEL SECURITY" 42501 'RP03c the login cannot alter the registry table'
sqlstate_is "DROP TABLE $REG" 42501 'RP03d the login cannot drop the registry table'
sqlstate_is "SET session_replication_role = replica" 42501 'RP03e the login cannot switch off triggers with session_replication_role'
sqlstate_is "SET ROLE app_migrator" 42501 'RP03f the login cannot become the migration owner'
sqlstate_is "SET ROLE platform_admin" 42501 'RP03g the login cannot become platform_admin'
sqlstate_is "SET ROLE app_relay" 42501 'RP03h the login cannot become app_relay'
sqlstate_is "SET ROLE postgres" 42501 'RP03i the login cannot become the superuser'

# ---- RP04: a GRANT by the login changes nothing (it holds no grant option; PostgreSQL warns and grants nothing)
probe "GRANT UPDATE, DELETE, INSERT ON $REG TO $ROLE" >/dev/null
acl_after_grant=$(adm "SELECT relacl::text FROM pg_class WHERE oid = '$REG'::regclass")
chk "'$acl_after_grant' = '$acl_before'" 'RP04a a GRANT attempted by the login left the registry ACL unchanged'
sqlstate_is "UPDATE $REG SET classification = classification" 42501 'RP04b the UPDATE is still refused after the attempted GRANT'

# ---- RP05: reading stays allowed (the guard functions and the merge workflow need it), and nothing changed
sqlstate_is "SELECT count(*) FROM $REG" OK 'RP05a the login can still read the registry'
sqlstate_is "SELECT count(*) FROM core.unregistered_person_references()" OK 'RP05b the schema guard function is callable by the login'
after=$(adm "SELECT md5(string_agg(t::text, '|' ORDER BY t::text)) FROM $REG t")
chk "'$after' = '$before' AND (SELECT count(*) FROM $REG) = $rows_before" 'RP05c after every attempt the registry rows are byte-for-byte unchanged'
chk "(SELECT relacl::text FROM pg_class WHERE oid = '$REG'::regclass) = '$acl_before'" 'RP05d after every attempt the registry ACL is unchanged'
