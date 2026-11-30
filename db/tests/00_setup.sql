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
