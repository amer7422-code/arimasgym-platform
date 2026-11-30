-- 20_roles_privileges.sql
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'

-- P01 no role may bypass RLS or be superuser
SELECT tt.assert(
  (SELECT count(*) FROM pg_roles
    WHERE rolname IN ('app_migrator','app_runtime','app_relay','app_reporting','platform_admin','clinic_runtime')
      AND (rolsuper OR rolbypassrls)) = 0,
  'P01 no application role is superuser or BYPASSRLS');

-- P02 the runtime owns nothing
SELECT tt.assert(
  (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'core' AND pg_get_userbyid(c.relowner) <> 'app_migrator') = 0,
  'P02 every core object is owned by app_migrator, none by runtime');

-- P03 runtime cannot turn RLS off, change policies or become the migrator
-- SESSION AUTHORIZATION (not just ROLE) so that SET ROLE rights are evaluated as for a real app_runtime login,
-- not as for the superuser running this test.
BEGIN;
SET LOCAL SESSION AUTHORIZATION app_runtime;
SELECT tt.expect_error('ALTER TABLE core.branches DISABLE ROW LEVEL SECURITY', 'P03a runtime cannot disable RLS');
SELECT tt.expect_error('DROP POLICY tenant_isolation ON core.branches', 'P03b runtime cannot drop policies');
SELECT tt.expect_error('SET LOCAL ROLE app_migrator', 'P03c runtime cannot assume the migrator role');
SELECT tt.expect_error('SET LOCAL ROLE platform_admin', 'P03d runtime cannot assume platform_admin');
SELECT tt.expect_error('CREATE TABLE core.rogue (x int)', 'P03e runtime cannot create tables in core');
SELECT tt.expect_error('CREATE TABLE public.rogue (x int)', 'P03f runtime cannot create tables in public');
COMMIT;

-- P04 PUBLIC has no table privileges in core
SELECT tt.assert(
  (SELECT count(*) FROM information_schema.role_table_grants WHERE table_schema = 'core' AND grantee = 'PUBLIC') = 0,
  'P04 nothing in core is granted to PUBLIC');

-- P05 outbox relay: sees all tenants, may only change delivery columns
INSERT INTO core.outbox_messages (id, tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload) VALUES
  ('00000000-0000-7000-8000-0000000000e1', :'A', 'x', core.uuid_v7(), 'finance.invoice.issued', 1, '{"n":1}'),
  ('00000000-0000-7000-8000-0000000000e2', :'B', 'x', core.uuid_v7(), 'finance.invoice.issued', 1, '{"n":2}');
BEGIN;
SET LOCAL ROLE app_relay;
SELECT tt.assert(count(DISTINCT tenant_id) = 2, 'P05a relay sees outbox rows of both tenants') FROM core.outbox_messages;
SELECT tt.expect_error($q$UPDATE core.outbox_messages SET payload = '{"tampered":true}'$q$, 'P05b relay cannot modify payload');
SELECT tt.expect_error($q$UPDATE core.outbox_messages SET tenant_id = tenant_id$q$, 'P05c relay cannot modify tenant_id');
WITH u AS (UPDATE core.outbox_messages SET published_at = now(), attempts = attempts + 1 WHERE id = '00000000-0000-7000-8000-0000000000e1' RETURNING 1)
SELECT tt.assert(count(*) = 1, 'P05d relay can mark a message published') FROM u;
SELECT tt.expect_error('SELECT * FROM core.branches', 'P05e relay has no access to branches');
COMMIT;

-- P06 reserved roles have no data access yet
BEGIN;
SET LOCAL ROLE app_reporting;
SELECT tt.expect_error('SELECT * FROM core.tenants', 'P06a app_reporting has no grants yet');
COMMIT;
BEGIN;
SET LOCAL ROLE clinic_runtime;
SELECT tt.expect_error('SELECT * FROM core.tenants', 'P06b clinic_runtime has no grants in core');
COMMIT;

-- P07 app_runtime sees nothing from the outbox of another tenant
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.assert(count(*) = 1 AND bool_and(tenant_id = :'A'::uuid), 'P07 runtime sees only its tenant''s outbox rows') FROM core.outbox_messages;
COMMIT;
