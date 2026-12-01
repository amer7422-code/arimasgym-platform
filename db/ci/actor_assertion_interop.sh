#!/usr/bin/env bash
# Follow-up F-5 (migration 0017): the REAL TypeScript issuer (src/security/actor-assertion.ts) against the REAL database verifier.
# The SQL suite signs with a test helper written in SQL; this check proves the two independent implementations agree byte for byte:
#   AI-1  an assertion minted by Node is accepted by core.assume_actor and names the right actor (provisioned through db/ops/actor_assertion_keys.sql)
#   AI-2  the same assertion in a LATER transaction is refused (replay)
#   AI-3  an assertion minted with another secret is refused
#   AI-4  an assertion minted for tenant B is refused in tenant A's context
#   AI-5  an assertion minted 400 s ago (60 s life) is refused as expired
#   AI-6  the issuer itself refuses a life over 300 s (the database would too)
#   AI-7  the key provisioning script does not print the secret
# Needs psql, node and tsx. Throwaway database; nothing here is a secret (random per run).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-postgres}" PGPASSWORD="${PGPASSWORD:-postgres}"
TSX="${TSX:-npx tsx}"
DB=gym_f5_interop
A=00000000-0000-7000-8000-00000000000a
B=00000000-0000-7000-8000-00000000000b
ACTOR=00000000-0000-7000-8000-0000000f0a21
fail=0
bad() { echo "AI FAIL: $*"; fail=1; }
ok() { echo "AI ok:   $*"; }

psql -v ON_ERROR_STOP=1 -qd postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" -c "CREATE DATABASE $DB" || exit 2
export PGDATABASE=$DB
db/migrate.sh > /tmp/f5_interop_migrate.log 2>&1 || { echo "migration failed"; tail -5 /tmp/f5_interop_migrate.log; exit 2; }
psql -v ON_ERROR_STOP=1 -q -c "INSERT INTO core.tenants (id, slug, legal_name, name_en, reporting_currency) VALUES ('$A','tenant-a','Tenant A LLC','Tenant A','EGP'),('$B','tenant-b','Tenant B LLC','Tenant B','SAR')" || exit 2

SECRET_HEX="$(node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))')"
OTHER_HEX="$(node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))')"
export ACTOR_ASSERTION_KEY_HEX="$SECRET_HEX"
prov="$(psql -v ON_ERROR_STOP=1 -v kid=ci1 -f db/ops/actor_assertion_keys.sql 2>&1)" || { echo "$prov"; bad "key provisioning script failed"; exit 1; }
if echo "$prov" | grep -q "$SECRET_HEX"; then bad "AI-7 the provisioning script printed the secret"; else ok "AI-7 the provisioning script did not print the secret"; fi

mint() { # <secret hex> <tenant> [extra env assignments...]
  local sec="$1" ten="$2"; shift 2
  env KID=ci1 SECRET_HEX="$sec" TENANT="$ten" ACTOR="$ACTOR" "$@" $TSX db/ci/actor_assertion_mint.ts
}
run_as_runtime() { # <tenant> <sql after set_tenant>
  psql -v ON_ERROR_STOP=1 -qAt <<SQL
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant('$1');
$2
COMMIT;
SQL
}

T1="$(mint "$SECRET_HEX" "$A")" || { bad "mint failed"; exit 1; }
res="$(run_as_runtime "$A" "SELECT core.assume_actor('$T1'), core.current_actor_id();" | tail -1)"
[ "$res" = "OK|$ACTOR" ] && ok "AI-1 Node-minted assertion accepted, actor $ACTOR" || bad "AI-1 expected OK|$ACTOR, got '$res'"

res="$(run_as_runtime "$A" "SELECT core.assume_actor('$T1');" | tail -1)"
[ "$res" = "REFUSED" ] && ok "AI-2 the same assertion in a later transaction is refused" || bad "AI-2 expected REFUSED, got '$res'"

T3="$(mint "$OTHER_HEX" "$A")"
res="$(run_as_runtime "$A" "SELECT core.assume_actor('$T3');" | tail -1)"
[ "$res" = "REFUSED" ] && ok "AI-3 assertion signed with another secret is refused" || bad "AI-3 expected REFUSED, got '$res'"

T4="$(mint "$SECRET_HEX" "$B")"
res="$(run_as_runtime "$A" "SELECT core.assume_actor('$T4');" | tail -1)"
[ "$res" = "REFUSED" ] && ok "AI-4 assertion for tenant B is refused in tenant A" || bad "AI-4 expected REFUSED, got '$res'"

T5="$(mint "$SECRET_HEX" "$A" NOW_EPOCH=$(( $(date +%s) - 400 )) TTL=60)"
res="$(run_as_runtime "$A" "SELECT core.assume_actor('$T5');" | tail -1)"
[ "$res" = "REFUSED" ] && ok "AI-5 assertion issued 400 s ago is refused as expired" || bad "AI-5 expected REFUSED, got '$res'"

if mint "$SECRET_HEX" "$A" TTL=301 > /dev/null 2>&1; then bad "AI-6 the issuer minted a 301 s assertion"; else ok "AI-6 the issuer refuses a life over 300 s"; fi

reasons="$(psql -qAt -c "SELECT string_agg(reason || ':' || count, ',' ORDER BY reason) FROM (SELECT reason, count(*) FROM core.actor_assertion_events GROUP BY reason) s")"
echo "trace rows by reason: $reasons"
case "$reasons" in *bad_signature*expired*ok*replayed*tenant_mismatch*) ok "trace holds ok, replayed, bad_signature, tenant_mismatch and expired" ;; *) bad "trace rows incomplete: $reasons" ;; esac

psql -qd postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE)" > /dev/null
[ "$fail" = 0 ] && echo "ACTOR ASSERTION INTEROP: PASS" || { echo "ACTOR ASSERTION INTEROP: FAIL"; exit 1; }
