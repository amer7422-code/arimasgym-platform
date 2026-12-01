-- 00_setup.sql: test helpers + fixtures. Run as superuser in a THROWAWAY test database only.
\set ON_ERROR_STOP on

CREATE SCHEMA IF NOT EXISTS tt;
GRANT USAGE ON SCHEMA tt TO PUBLIC;

CREATE OR REPLACE FUNCTION tt.assert(p_ok boolean, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN
    RAISE EXCEPTION 'TEST FAILED: %', p_msg;
  END IF;
  RAISE NOTICE 'PASS: %', p_msg;
END $$;

-- Runs p_sql and requires it to raise ANY error (inside a subtransaction, so the caller's transaction survives).
CREATE OR REPLACE FUNCTION tt.expect_error(p_sql text, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE failed boolean := false;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    failed := true;
  END;
  IF NOT failed THEN
    RAISE EXCEPTION 'TEST FAILED (expected an error, got none): %', p_msg;
  END IF;
  RAISE NOTICE 'PASS: %', p_msg;
END $$;

GRANT EXECUTE ON FUNCTION tt.assert(boolean, text), tt.expect_error(text, text) TO PUBLIC;

-- table used by the concurrency test
CREATE TABLE IF NOT EXISTS tt.seq_log (v bigint NOT NULL);
GRANT INSERT, SELECT ON tt.seq_log TO PUBLIC;

-- Fixtures (superuser bypasses RLS, so these are inserted directly)
INSERT INTO core.tenants (id, slug, legal_name, name_en, reporting_currency) VALUES
  ('00000000-0000-7000-8000-00000000000a', 'tenant-a', 'Tenant A LLC', 'Tenant A', 'EGP'),
  ('00000000-0000-7000-8000-00000000000b', 'tenant-b', 'Tenant B LLC', 'Tenant B', 'SAR')
ON CONFLICT DO NOTHING;

INSERT INTO core.branches (id, tenant_id, code, name_en, timezone, functional_currency) VALUES
  ('00000000-0000-7000-8000-0000000000a1', '00000000-0000-7000-8000-00000000000a', 'A1', 'A Main',  'Africa/Cairo', 'EGP'),
  ('00000000-0000-7000-8000-0000000000a2', '00000000-0000-7000-8000-00000000000a', 'A2', 'A Annex', 'Africa/Cairo', 'EGP'),
  ('00000000-0000-7000-8000-0000000000b1', '00000000-0000-7000-8000-00000000000b', 'B1', 'B Main',  'Asia/Riyadh', 'SAR')
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------- F-5 test issuer (THROWAWAY TEST DATABASES ONLY)
-- A fixed test key and a SQL stand-in for the identity issuer. The secret below is public in the repository: it exists only so that the suite can
-- sign assertions. A real database gets its keys from db/ops/actor_assertion_keys.sql, never from a migration or a test.
INSERT INTO core.actor_assertion_keys (kid, secret) VALUES ('test1', decode(repeat('ab', 32), 'hex')) ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION tt.b64url(p_in bytea) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT rtrim(translate(replace(encode(p_in, 'base64'), E'\n', ''), '+/', '-_'), '=') $$;

-- Mints an assertion exactly as src/security/actor-assertion.ts does. Every parameter can be bent to build a refusal case.
CREATE OR REPLACE FUNCTION tt.mint(p_tenant uuid, p_actor uuid, p_jti uuid DEFAULT gen_random_uuid(), p_iat bigint DEFAULT NULL, p_ttl int DEFAULT 60,
                                   p_kid text DEFAULT 'test1', p_secret bytea DEFAULT NULL) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_iat bigint := coalesce(p_iat, floor(extract(epoch FROM now()))::bigint);
  v_secret bytea := coalesce(p_secret, (SELECT k.secret FROM core.actor_assertion_keys k WHERE k.kid = p_kid));
  v_payload text;
BEGIN
  v_payload := tt.b64url(convert_to(jsonb_build_object('v', 1, 'kid', p_kid, 't', p_tenant, 'a', p_actor, 'j', p_jti, 'iat', v_iat, 'exp', v_iat + p_ttl)::text, 'UTF8'));
  RETURN v_payload || '.' || tt.b64url(core.hmac_sha256(v_secret, convert_to(v_payload, 'UTF8')));
END $$;

-- The legitimate path in one call: a fresh assertion for the CURRENT tenant, assumed in the current transaction. Raises when refused.
CREATE OR REPLACE FUNCTION tt.as_actor(p_actor uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF core.assume_actor(tt.mint(core.current_tenant_id(), p_actor)) <> 'OK' THEN
    RAISE EXCEPTION 'tt.as_actor: the assertion was refused';
  END IF;
END $$;
GRANT EXECUTE ON FUNCTION tt.b64url(bytea), tt.mint(uuid, uuid, uuid, bigint, int, text, bytea), tt.as_actor(uuid) TO PUBLIC;
