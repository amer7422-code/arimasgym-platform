-- 0002_core_helpers.sql  (Phase 1B-2, 1B-5)
-- Schema `core` (domain D02 + platform kernel) and shared helper functions.
SET ROLE app_migrator;

CREATE SCHEMA core AUTHORIZATION app_migrator;
REVOKE ALL ON SCHEMA core FROM PUBLIC;
GRANT USAGE ON SCHEMA core TO app_runtime, app_relay, app_reporting, platform_admin;

-- UUID v7 (time-ordered). PostgreSQL 16 has no built-in generator.
-- 48-bit unix-ms prefix + random bits; version nibble forced to 7 (gen_random_uuid yields 4, so set bits 52 and 53).
CREATE FUNCTION core.uuid_v7() RETURNS uuid
LANGUAGE sql VOLATILE PARALLEL SAFE AS $$
  SELECT encode(
    set_bit(set_bit(
      overlay(uuid_send(gen_random_uuid())
              placing substring(int8send(floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint) FROM 3)
              FROM 1 FOR 6),
      52, 1), 53, 1),
    'hex')::uuid
$$;

-- Current tenant from the transaction-local setting. Unset or empty -> NULL -> every RLS predicate is NULL (fail closed).
-- A malformed value raises an error instead of matching anything.
CREATE FUNCTION core.current_tenant_id() RETURNS uuid
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT nullif(current_setting('app.tenant_id', true), '')::uuid
$$;

-- The ONLY sanctioned way to set tenant context. is_local = true (transaction-local), so it is safe under
-- transaction pooling: nothing survives COMMIT/ROLLBACK to leak into the next client on the same connection.
CREATE FUNCTION core.set_tenant(p_tenant uuid) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF p_tenant IS NULL THEN
    RAISE EXCEPTION 'tenant id must not be null' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  PERFORM set_config('app.tenant_id', p_tenant::text, true);
END $$;

CREATE FUNCTION core.touch_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

CREATE FUNCTION core.forbid_tenant_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
    RAISE EXCEPTION 'tenant_id is immutable' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.forbid_mutation() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION '%.% is append-only (% not allowed)', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP
    USING ERRCODE = 'integrity_constraint_violation';
END $$;

GRANT EXECUTE ON FUNCTION core.uuid_v7(), core.current_tenant_id(), core.set_tenant(uuid)
  TO app_runtime, app_relay, platform_admin;

RESET ROLE;
