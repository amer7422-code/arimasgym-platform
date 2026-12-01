-- 40_structure.sql: auto-iterating guard. It fails when ANY table in `core` that carries tenant data
-- lacks RLS, FORCE RLS or a policy, so the next domain's migration cannot forget it.
\set ON_ERROR_STOP on

-- S01 every table with a tenant_id column has RLS enabled, forced, and at least one policy
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(c.relname, ', ') INTO bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'core'
   WHERE c.relkind = 'r'
     AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped)
     AND ( NOT c.relrowsecurity OR NOT c.relforcerowsecurity
           OR NOT EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid) );
  PERFORM tt.assert(bad IS NULL, 'S01 every tenant-owned table has RLS enabled + forced + a policy' || coalesce(' (VIOLATORS: ' || bad || ')', ''));
END $$;

-- S02 every tenant-owned table has a policy for app_runtime that checks tenant_id against the context
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(c.relname, ', ') INTO bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'core'
   WHERE c.relkind = 'r'
     AND c.relname NOT IN ('tenants')
     AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped)
     AND NOT EXISTS (
       SELECT 1 FROM pg_policy p
        WHERE p.polrelid = c.oid
          AND 'app_runtime'::regrole::oid = ANY (p.polroles)
          AND pg_get_expr(p.polqual, p.polrelid) LIKE '%current_tenant_id()%'
          AND pg_get_expr(p.polwithcheck, p.polrelid) LIKE '%current_tenant_id()%');
  PERFORM tt.assert(bad IS NULL, 'S02 each tenant table has an app_runtime policy with USING and WITH CHECK on current_tenant_id()' || coalesce(' (VIOLATORS: ' || bad || ')', ''));
END $$;

-- S03 tables WITHOUT tenant_id are an explicit allow-list (tenants itself; the global event registry; the platform-defined permission catalogue; the platform-defined person relationship registry)
DO $$
DECLARE extra text;
BEGIN
  SELECT string_agg(c.relname, ', ') INTO extra
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'core'
   WHERE c.relkind = 'r'
     AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped)
     AND c.relname NOT IN ('tenants', 'domain_event_registry', 'permissions', 'plans', 'plan_entitlements', 'plan_permissions', 'platform_counters', 'person_relationship_registry');
  PERFORM tt.assert(extra IS NULL, 'S03 no unexpected table without tenant_id' || coalesce(' (UNEXPECTED: ' || extra || ')', ''));
END $$;

-- S04 every foreign key between two tenant-owned tables includes tenant_id (composite)
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(con.conname, ', ') INTO bad
    FROM pg_constraint con
    JOIN pg_class src ON src.oid = con.conrelid
    JOIN pg_class dst ON dst.oid = con.confrelid
    JOIN pg_namespace n ON n.oid = src.relnamespace AND n.nspname = 'core'
   WHERE con.contype = 'f'
     AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = dst.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped)
     AND NOT EXISTS (SELECT 1 FROM unnest(con.conkey) k JOIN pg_attribute a ON a.attrelid = src.oid AND a.attnum = k WHERE a.attname = 'tenant_id');
  PERFORM tt.assert(bad IS NULL, 'S04 FKs between tenant tables are composite on tenant_id' || coalesce(' (VIOLATORS: ' || bad || ')', ''));
END $$;

-- S05 no SECURITY DEFINER functions (they would run with the owner's rights and could bypass the model)
SELECT tt.assert(
  (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'core' AND p.prosecdef) = 0,
  'S05 no SECURITY DEFINER functions in core');

-- S06 all money/time types: no float columns in core
SELECT tt.assert(
  (SELECT count(*) FROM information_schema.columns
    WHERE table_schema = 'core' AND data_type IN ('real','double precision')) = 0,
  'S06 no floating-point columns in core');

-- S07 all timestamp columns are timestamptz
SELECT tt.assert(
  (SELECT count(*) FROM information_schema.columns
    WHERE table_schema = 'core' AND data_type = 'timestamp without time zone') = 0,
  'S07 no timestamp-without-time-zone columns in core');
