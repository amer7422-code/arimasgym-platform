-- Columns that COULD hold a Person id without a foreign key (soft references). Used by db/ci/person_review_checks.sh.
-- A column is a candidate when it lives in an application schema, is neither part of a primary key nor of any foreign key, and
-- is uuid / uuid[] / json / jsonb typed, or has "person" in its name (any type).
-- LIMIT OF THIS QUERY (stated, not hidden): it cannot see a Person id stored in a text, bigint or bytea column whose name does not contain
-- "person", nor inside a json/jsonb value that was classified as not holding one. It is a review tripwire, not a proof of absence.
WITH cols AS (
  SELECT c.oid AS rel, n.nspname, c.relname, a.attnum, a.attname, format_type(a.atttypid, a.atttypmod) AS typ
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid AND c.relkind IN ('r', 'p')
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE a.attnum > 0 AND NOT a.attisdropped
    AND n.nspname NOT IN ('pg_catalog', 'information_schema', 'pg_toast', 'tt', 'public')
    AND n.nspname NOT LIKE 'pg\_%'
    AND (a.atttypid IN ('uuid'::regtype, 'uuid[]'::regtype, 'json'::regtype, 'jsonb'::regtype) OR a.attname ILIKE '%person%')
)
SELECT nspname || '.' || relname || '.' || attname || '|' || typ
FROM cols
WHERE NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = cols.rel AND k.contype IN ('p', 'f') AND cols.attnum = ANY (k.conkey))
ORDER BY 1;
