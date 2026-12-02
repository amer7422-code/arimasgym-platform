-- Objects that exist ONLY in SQL because Prisma cannot represent them (ADR-29: SQL is authoritative, Prisma mirrors what it can).
-- Used by db/ci/person_review_checks.sh, which compares this output with db/ci/sql-authoritative-constraints.expected.
--   optional-composite-fk : a composite foreign key with a nullable member column other than tenant_id
--   partial-unique-index  : a unique index with a WHERE clause
-- Both kinds are invisible to `prisma migrate diff` in one direction or the other (the FK shows up as a pinned DropForeignKey,
-- the partial index is not reported at all), so a silent drop would not be caught by Prisma validation. This list is what catches it.
SELECT 'optional-composite-fk|' || c.conrelid::regclass::text || '|' || c.conname::text || '|' || pg_get_constraintdef(c.oid)
FROM pg_constraint c
JOIN pg_namespace n ON n.oid = c.connamespace
WHERE c.contype = 'f' AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND cardinality(c.conkey) > 1
  AND EXISTS (SELECT 1 FROM unnest(c.conkey) AS k(attnum)
              JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
              WHERE NOT a.attnotnull AND a.attname <> 'tenant_id')
UNION ALL
SELECT 'partial-unique-index|' || i.indrelid::regclass::text || '|' || ic.relname::text || '|' || pg_get_indexdef(i.indexrelid)
FROM pg_index i
JOIN pg_class ic ON ic.oid = i.indexrelid
JOIN pg_namespace n ON n.oid = ic.relnamespace
WHERE i.indisunique AND i.indpred IS NOT NULL AND n.nspname NOT IN ('pg_catalog', 'information_schema')
UNION ALL
-- exclusion-constraint : an EXCLUDE constraint (Phase 1C dose 1C-6, core.resource_holds). Prisma has no representation for it at all, so
-- a silent drop of the overlap guard would not be caught by `prisma migrate diff`; this list is what catches it.
SELECT 'exclusion-constraint|' || c.conrelid::regclass::text || '|' || c.conname::text || '|' || pg_get_constraintdef(c.oid)
FROM pg_constraint c
JOIN pg_namespace n ON n.oid = c.connamespace
WHERE c.contype = 'x' AND n.nspname NOT IN ('pg_catalog', 'information_schema');
