-- 0012_core_person_relationship_registry.sql: Phase 1C dose 1C-4, owner authorisation of 2026-12-01 (item 3).
-- A central registry of every table column that references core.persons, each with an explicit classification:
--   REPOINTABLE          an operational relationship a merge may move from the merged person to the survivor (and an unmerge may move back)
--   IMMUTABLE_HISTORICAL history that is never moved: it keeps naming the original person (consent, merge evidence, access events, ...)
--   FINANCIAL_SPECIAL    money records (orders, receipts, payments, invoices, ledger entries): never moved by a merge, special handling only
--   CLINICAL_SENSITIVE   clinical or sensitive records: never moved by a merge, domain-specific authorisation only
-- Only REPOINTABLE rows are ever touched by a merge. There is no blanket foreign-key update anywhere.
-- The registry is a global catalogue (no tenant data, no RLS): written by migrations only, read-only for every runtime role.
-- Schema guard: core.unregistered_person_references() lists foreign keys to core.persons that have no registry row, and
-- core.stale_person_registry_entries() lists registry rows whose foreign key no longer exists. Both must be empty (tests PR-*).
-- The future domains (CRM, members, contracts, check-ins, POS, invoices, training, nutrition, clinical, bookings, notifications,
-- staff) are classified in docs/phase-1c/PERSON-RELATIONSHIP-REGISTRY.md. They are architecture, not tables that exist.
-- Limit: the guard sees foreign keys. A soft reference (a uuid with no constraint) cannot be detected; a domain migration must not use one.
SET ROLE app_migrator;

CREATE TABLE core.person_relationship_registry (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  ref_schema     text NOT NULL,
  ref_table      text NOT NULL,
  ref_column     text NOT NULL,
  pk_column      text NOT NULL DEFAULT 'id',
  classification text NOT NULL,
  handling       text NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (ref_schema, ref_table, ref_column),
  CONSTRAINT person_registry_identifier_check CHECK (ref_schema ~ '^[a-z][a-z0-9_]*$' AND ref_table ~ '^[a-z][a-z0-9_]*$'
                                                      AND ref_column ~ '^[a-z][a-z0-9_]*$' AND pk_column ~ '^[a-z][a-z0-9_]*$'),
  CONSTRAINT person_registry_classification_check CHECK (classification IN ('REPOINTABLE','IMMUTABLE_HISTORICAL','FINANCIAL_SPECIAL','CLINICAL_SENSITIVE')),
  CONSTRAINT person_registry_handling_check CHECK (length(btrim(handling)) BETWEEN 10 AND 500)
);

-- A REPOINTABLE row names a real table that has tenant_id, the person column and the primary-key column (the merge moves rows by key).
CREATE FUNCTION core.person_registry_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE v_missing text;
BEGIN
  IF NEW.classification = 'REPOINTABLE' THEN
    SELECT string_agg(c, ', ') INTO v_missing
      FROM unnest(ARRAY['tenant_id', NEW.ref_column, NEW.pk_column]) AS c
     WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns i
                        WHERE i.table_schema = NEW.ref_schema AND i.table_name = NEW.ref_table AND i.column_name = c);
    IF v_missing IS NOT NULL OR NOT EXISTS (SELECT 1 FROM information_schema.columns i
                                             WHERE i.table_schema = NEW.ref_schema AND i.table_name = NEW.ref_table) THEN
      RAISE EXCEPTION 'a REPOINTABLE relationship needs the table %.% with columns tenant_id, % and % (missing: %)',
        NEW.ref_schema, NEW.ref_table, NEW.ref_column, NEW.pk_column, coalesce(v_missing, 'the table') USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER person_registry_guard BEFORE INSERT ON core.person_relationship_registry FOR EACH ROW EXECUTE FUNCTION core.person_registry_guard();

-- Foreign keys to core.persons whose referencing column has no registry row. Empty when the registry is complete.
CREATE FUNCTION core.unregistered_person_references()
RETURNS TABLE (constraint_name name, ref_schema name, ref_table name, ref_column name)
LANGUAGE sql STABLE AS $$
  SELECT c.conname, n.nspname, t.relname, a.attname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    CROSS JOIN LATERAL unnest(c.conkey) AS k(attnum)
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
   WHERE c.contype = 'f' AND c.confrelid = 'core.persons'::regclass AND a.attname <> 'tenant_id'
     AND NOT EXISTS (SELECT 1 FROM core.person_relationship_registry r
                      WHERE r.ref_schema = n.nspname AND r.ref_table = t.relname AND r.ref_column = a.attname)
   ORDER BY n.nspname, t.relname, a.attname
$$;

-- Registry rows with no matching foreign key to core.persons (a renamed or dropped column leaves a stale row).
CREATE FUNCTION core.stale_person_registry_entries()
RETURNS TABLE (id uuid, ref_schema text, ref_table text, ref_column text)
LANGUAGE sql STABLE AS $$
  SELECT r.id, r.ref_schema, r.ref_table, r.ref_column
    FROM core.person_relationship_registry r
   WHERE NOT EXISTS (
     SELECT 1 FROM pg_constraint c
       JOIN pg_class t ON t.oid = c.conrelid
       JOIN pg_namespace n ON n.oid = t.relnamespace
       CROSS JOIN LATERAL unnest(c.conkey) AS k(attnum)
       JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
      WHERE c.contype = 'f' AND c.confrelid = 'core.persons'::regclass
        AND n.nspname = r.ref_schema AND t.relname = r.ref_table AND a.attname = r.ref_column)
   ORDER BY r.ref_schema, r.ref_table, r.ref_column
$$;

-- The relationships that exist today (all in 0011). Everything here is history that a merge must never move.
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES
  ('core', 'persons',         'merged_into',  'IMMUTABLE_HISTORICAL', 'Points a merged person at its survivor; written by the merge and cleared by an unmerge only.'),
  ('core', 'person_merges',   'survivor_id',  'IMMUTABLE_HISTORICAL', 'Append-only merge evidence; never moved, never rewritten.'),
  ('core', 'person_merges',   'merged_id',    'IMMUTABLE_HISTORICAL', 'Append-only merge evidence; never moved, never rewritten.'),
  ('core', 'consent_records', 'person_id',    'IMMUTABLE_HISTORICAL', 'Consent stays owned by the person who gave it: not copied, not moved, not inherited by a survivor.');

REVOKE ALL ON core.person_relationship_registry FROM PUBLIC;
GRANT SELECT ON core.person_relationship_registry TO app_runtime, platform_admin;
REVOKE ALL ON FUNCTION core.person_registry_guard(), core.unregistered_person_references(), core.stale_person_registry_entries() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.unregistered_person_references(), core.stale_person_registry_entries() TO app_runtime, platform_admin;

RESET ROLE;
