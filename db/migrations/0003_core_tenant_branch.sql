-- 0003_core_tenant_branch.sql  (Phase 1B-4)
-- Tenant, Branch, per-tenant sequence counters. RLS is created in the SAME migration as each table.
SET ROLE app_migrator;

CREATE TABLE core.tenants (
  id                 uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  slug               text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
  legal_name         text NOT NULL CHECK (length(btrim(legal_name)) > 0),
  name_ar            text,
  name_en            text,
  reporting_currency char(3) NOT NULL CHECK (reporting_currency ~ '^[A-Z]{3}$'),
  default_language   text NOT NULL DEFAULT 'ar' CHECK (default_language IN ('ar','en')),
  status             text NOT NULL DEFAULT 'TRIAL' CHECK (status IN ('TRIAL','ACTIVE','SUSPENDED','CLOSED')),
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  deleted_at         timestamptz,
  CHECK (name_ar IS NOT NULL OR name_en IS NOT NULL)
);
CREATE TRIGGER tenants_touch BEFORE UPDATE ON core.tenants FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();

ALTER TABLE core.tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.tenants FORCE ROW LEVEL SECURITY;
-- the runtime may see only its own tenant row; creating/changing tenants is a platform_admin action
CREATE POLICY tenant_isolation ON core.tenants FOR SELECT TO app_runtime
  USING (id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.tenants FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE core.branches (
  id                  uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id           uuid NOT NULL REFERENCES core.tenants(id),
  code                text NOT NULL CHECK (code ~ '^[A-Z0-9_-]{1,32}$'),
  name_ar             text,
  name_en             text,
  timezone            text NOT NULL,                         -- IANA name, validated by trigger
  functional_currency char(3) NOT NULL CHECK (functional_currency ~ '^[A-Z]{3}$'),
  default_language    text NOT NULL DEFAULT 'ar' CHECK (default_language IN ('ar','en')),
  status              text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','CLOSED')),
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  deleted_at          timestamptz,
  CHECK (name_ar IS NOT NULL OR name_en IS NOT NULL),
  UNIQUE (tenant_id, id),                                    -- target for composite FKs from every domain
  UNIQUE (tenant_id, code)
);

CREATE FUNCTION core.validate_branch() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = NEW.timezone) THEN
    RAISE EXCEPTION 'invalid IANA timezone: %', NEW.timezone USING ERRCODE = 'invalid_parameter_value';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER branches_validate BEFORE INSERT OR UPDATE OF timezone ON core.branches
  FOR EACH ROW EXECUTE FUNCTION core.validate_branch();
CREATE TRIGGER branches_touch BEFORE UPDATE ON core.branches
  FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER branches_tenant_immutable BEFORE UPDATE ON core.branches
  FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();

ALTER TABLE core.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.branches FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.branches FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.branches FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
-- Per-tenant numbering. The counter row is updated in the caller's transaction, so a rollback also rolls the
-- number back (no gaps from aborted work) and concurrent callers on one series serialize on the row lock.
-- Series that may tolerate gaps and need higher throughput are a later, explicit decision (ADR-17, U-08).
CREATE TABLE core.sequence_counters (
  tenant_id  uuid NOT NULL REFERENCES core.tenants(id),
  series     text NOT NULL CHECK (series ~ '^[a-z0-9_.]{1,64}$'),
  last_value bigint NOT NULL DEFAULT 0 CHECK (last_value >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, series)
);
CREATE TRIGGER sequence_counters_touch BEFORE UPDATE ON core.sequence_counters
  FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();

ALTER TABLE core.sequence_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.sequence_counters FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.sequence_counters FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.sequence_counters FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

CREATE FUNCTION core.next_sequence(p_series text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
  t uuid := core.current_tenant_id();
  v bigint;
BEGIN
  IF t IS NULL THEN
    RAISE EXCEPTION 'tenant context not set' USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO core.sequence_counters (tenant_id, series, last_value)
  VALUES (t, p_series, 1)
  ON CONFLICT (tenant_id, series)
  DO UPDATE SET last_value = core.sequence_counters.last_value + 1
  RETURNING last_value INTO v;
  RETURN v;
END $$;
GRANT EXECUTE ON FUNCTION core.next_sequence(text) TO app_runtime, platform_admin;

RESET ROLE;
