#!/usr/bin/env bash
# Phase 1C-4 review remediation, items 4 and 5. Static and catalogue checks on a freshly migrated database.
#   PR-1  SQL-authoritative objects (optional composite foreign keys, partial unique indexes) equal the pinned list, the pinned
#         foreign keys equal the Prisma diff pin one for one, and every one is documented in PRISMA-SQL-REPRESENTATION-GAPS.md.
#   PR-2  Soft Person references: every candidate column (uuid / uuid[] / json / jsonb, or "person" in the name, without a foreign
#         key) is in db/ci/soft-reference-columns.reviewed with a classification and, for a Person reference, a handling class.
#   PR-3  The foreign-key schema guard is clean (nothing unregistered, nothing stale) on the migrated schema.
#   PR-4  Negative proofs on throwaway copies: dropping a pinned index, dropping a pinned foreign key, and adding an unreviewed
#         uuid column each make the checks FAIL. A check that cannot fail proves nothing.
# The foreign-key guard does NOT detect soft references; PR-2 is a review tripwire, not a proof (see the limits stated in
# db/ci/soft_reference_candidates.sql). Needs psql only (no Prisma, no network).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-postgres}" PGPASSWORD="${PGPASSWORD:-postgres}"
OUT=/tmp/person_review; rm -rf "$OUT"; mkdir -p "$OUT"
DOC=docs/phase-1c/PRISMA-SQL-REPRESENTATION-GAPS.md
PINNED=db/ci/sql-authoritative-constraints.expected
DIFFPIN=db/ci/prisma-diff-allowed.expected
REVIEWED=db/ci/soft-reference-columns.reviewed
fail=0
bad() { echo "PR FAIL: $*"; fail=1; }
adm() { psql -v ON_ERROR_STOP=1 -qAt -d postgres -c "$1"; }

check_db() { # <database> <tag>: prints findings, returns the number of problems
  local db="$1" tag="$2" n=0
  psql -v ON_ERROR_STOP=1 -qAt -d "$db" -f db/ci/sql_authoritative_objects.sql | LC_ALL=C sort > "$OUT/$tag.sqlauth"
  if ! diff "$OUT/$tag.sqlauth" "$PINNED" > "$OUT/$tag.sqlauth.diff"; then
    echo "[$tag] SQL-authoritative objects differ from $PINNED:"; cat "$OUT/$tag.sqlauth.diff"; n=$((n+1))
  fi
  psql -v ON_ERROR_STOP=1 -qAt -d "$db" -f db/ci/soft_reference_candidates.sql | LC_ALL=C sort > "$OUT/$tag.cand"
  grep -vE '^[[:space:]]*(#|$)' "$REVIEWED" | awk -F'|' '{print $1"|"$2}' | LC_ALL=C sort > "$OUT/$tag.reviewed"
  if ! diff "$OUT/$tag.cand" "$OUT/$tag.reviewed" > "$OUT/$tag.soft.diff"; then
    echo "[$tag] soft-reference candidates differ from $REVIEWED ('<' = unreviewed column in the database, '>' = reviewed line with no column):"
    cat "$OUT/$tag.soft.diff"; n=$((n+1))
  fi
  if [ "$(psql -qAt -d "$db" -c "SELECT count(*) FROM core.unregistered_person_references()")" != "0" ]; then
    echo "[$tag] core.unregistered_person_references() is not empty"; n=$((n+1))
  fi
  if [ "$(psql -qAt -d "$db" -c "SELECT count(*) FROM core.stale_person_registry_entries()")" != "0" ]; then
    echo "[$tag] core.stale_person_registry_entries() is not empty"; n=$((n+1))
  fi
  return "$n"
}

echo "== PR environment =="
psql -qAt -d postgres -c "SELECT version()"
adm "DROP DATABASE IF EXISTS gym_review WITH (FORCE)" >/dev/null
adm "CREATE DATABASE gym_review" >/dev/null
PGDATABASE=gym_review db/migrate.sh > "$OUT/migrate.txt" 2>&1 || { cat "$OUT/migrate.txt"; bad "migrations failed on the review database"; exit 1; }
echo "migrated $(grep -c '^apply ' "$OUT/migrate.txt") files"

echo "== PR-1 SQL-authoritative objects are pinned, mirrored in the Prisma diff pin, and documented =="
check_db gym_review base; rc=$?
[ "$rc" -eq 0 ] || bad "base database failed $rc check(s)"
fk_pinned=$(grep '^optional-composite-fk|' "$PINNED" | awk -F'|' '{print $3}' | LC_ALL=C sort)
fk_diff=$(grep -oE 'DROP CONSTRAINT "[^"]+"' "$DIFFPIN" | sed -E 's/DROP CONSTRAINT "(.*)"/\1/' | LC_ALL=C sort)
if [ "$fk_pinned" = "$fk_diff" ]; then
  echo "the $(echo "$fk_pinned" | wc -l) pinned optional composite foreign keys equal the $(echo "$fk_diff" | wc -l) DropForeignKey entries of $DIFFPIN"
else
  bad "optional composite foreign keys differ from the Prisma diff pin"; diff <(echo "$fk_pinned") <(echo "$fk_diff")
fi
[ -f "$DOC" ] || bad "$DOC does not exist"
while IFS='|' read -r kind rel name _rest; do
  grep -qF -- "$name" "$DOC" 2>/dev/null || bad "$kind $name is not documented in $DOC"
done < "$PINNED"
echo "RESULT PR-1: pinned_objects=$(wc -l < "$PINNED") (fk=$(grep -c '^optional-composite-fk|' "$PINNED"), partial_unique_index=$(grep -c '^partial-unique-index|' "$PINNED"))"

echo "== PR-2 soft Person references: every candidate column is reviewed =="
bad_lines=$(grep -vE '^[[:space:]]*(#|$)' "$REVIEWED" | awk -F'|' '
  NF != 5 {print "malformed (need 5 fields): " $0; next}
  $3 !~ /^(NOT_PERSON|GENERIC_ID|GENERIC_CONTENT|LEDGER_ROW|PERSON_SOFT_REFERENCE)$/ {print "unknown classification: " $0; next}
  $3 == "PERSON_SOFT_REFERENCE" && $4 !~ /^(REPOINTABLE|IMMUTABLE_HISTORICAL|FINANCIAL_SPECIAL|CLINICAL_SENSITIVE)$/ {print "PERSON_SOFT_REFERENCE needs a registry handling class: " $0; next}
  $3 != "PERSON_SOFT_REFERENCE" && $4 != "-" {print "handling must be - unless PERSON_SOFT_REFERENCE: " $0; next}
  length($5) < 20 {print "reason too short: " $0}')
if [ -n "$bad_lines" ]; then bad "reviewed list has problems"; echo "$bad_lines"; fi
echo "RESULT PR-2: candidates=$(wc -l < "$OUT/base.cand") reviewed_lines=$(grep -cvE '^[[:space:]]*(#|$)' "$REVIEWED") person_soft_references=$(grep -c '|PERSON_SOFT_REFERENCE|' "$REVIEWED")"

echo "== PR-3 foreign-key schema guard on the migrated schema =="
echo "unregistered=$(psql -qAt -d gym_review -c 'SELECT count(*) FROM core.unregistered_person_references()') stale=$(psql -qAt -d gym_review -c 'SELECT count(*) FROM core.stale_person_registry_entries()')"

echo "== PR-4 the checks can fail: negative proofs on throwaway copies =="
neg() { # <tag> <sql to damage the copy> <what must be detected>
  adm "DROP DATABASE IF EXISTS gym_review_$1 WITH (FORCE)" >/dev/null
  adm "CREATE DATABASE gym_review_$1 TEMPLATE gym_review" >/dev/null
  psql -v ON_ERROR_STOP=1 -qAt -d "gym_review_$1" -c "$2" >/dev/null
  check_db "gym_review_$1" "$1" > "$OUT/$1.out" 2>&1; local r=$?
  if [ "$r" -gt 0 ]; then echo "detected ($3): $r check(s) failed as they must"; else bad "NOT detected: $3"; fi
  adm "DROP DATABASE IF EXISTS gym_review_$1 WITH (FORCE)" >/dev/null
}
neg dropidx "DROP INDEX core.persons_tenant_phone_active_uq" "a dropped partial unique index"
neg dropfk "ALTER TABLE core.person_merge_operations DROP CONSTRAINT person_merge_operations_tenant_id_approved_by_fkey" "a dropped optional composite foreign key"
neg dropunfk "ALTER TABLE core.person_unmerge_operations DROP CONSTRAINT person_unmerge_operations_tenant_id_rejected_by_fkey" "a dropped unmerge foreign key"
neg softcol "ALTER TABLE core.branches ADD COLUMN member_ref uuid" "a new uuid column without a foreign key and without review"
neg softname "ALTER TABLE core.branches ADD COLUMN person_ref text" "a new text column with person in its name and no foreign key"
neg softjson "ALTER TABLE core.branches ADD COLUMN extra_json jsonb" "a new jsonb column without review"
adm "DROP DATABASE IF EXISTS gym_review WITH (FORCE)" >/dev/null

echo "== PR summary: $([ "$fail" -eq 0 ] && echo PASS || echo FAIL) =="
exit "$fail"
