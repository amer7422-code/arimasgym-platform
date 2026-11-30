-- 10_isolation.sql: tenant isolation, run on ONE session across many transactions
-- (the same shape as a pooled connection being reused by different tenants).
-- Role switching uses SET LOCAL ROLE so it is valid under transaction pooling too.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set B1 '00000000-0000-7000-8000-0000000000b1'

-- I01 tenant A sees exactly its own branches
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.assert(count(*) = 2 AND bool_and(tenant_id = :'A'::uuid), 'I01 tenant A sees exactly its 2 branches') FROM core.branches;
COMMIT;

-- I02 tenant B sees only its branch
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'B');
SELECT tt.assert(count(*) = 1 AND bool_and(tenant_id = :'B'::uuid), 'I02 tenant B sees exactly its 1 branch') FROM core.branches;
COMMIT;

-- I03 POOL REUSE: next transaction on the same connection, no context -> nothing visible
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT tt.assert(coalesce(current_setting('app.tenant_id', true), '') = '', 'I03a tenant setting did not survive COMMIT');
SELECT tt.assert(count(*) = 0, 'I03b no tenant context -> zero branches visible (fail closed)') FROM core.branches;
SELECT tt.assert(count(*) = 0, 'I03c no tenant context -> zero tenants visible') FROM core.tenants;
COMMIT;

-- I04 context also does not survive ROLLBACK
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
ROLLBACK;
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT tt.assert(count(*) = 0, 'I04 context did not survive ROLLBACK') FROM core.branches;
COMMIT;

-- I05 cross-tenant write is rejected (WITH CHECK)
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.expect_error(format($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
  VALUES (%L, 'X1', 'Injected', 'Africa/Cairo', 'EGP')$q$, :'B'), 'I05 tenant A cannot insert a branch into tenant B');
COMMIT;

-- I06 cross-tenant update affects zero rows
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
WITH u AS (UPDATE core.branches SET name_en = 'hacked' WHERE id = :'B1' RETURNING 1)
SELECT tt.assert(count(*) = 0, 'I06 tenant A cannot update a tenant B branch (0 rows)') FROM u;
COMMIT;

-- I07 own-tenant write works
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
WITH u AS (UPDATE core.branches SET name_en = 'A Main (renamed)' WHERE id = :'A1' RETURNING 1)
SELECT tt.assert(count(*) = 1, 'I07 tenant A can update its own branch') FROM u;
COMMIT;

-- I08 no context -> insert fails
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT tt.expect_error($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
  VALUES ('00000000-0000-7000-8000-00000000000a', 'X2', 'NoCtx', 'Africa/Cairo', 'EGP')$q$, 'I08 insert without tenant context is rejected');
COMMIT;

-- I09 a row cannot be moved to another tenant
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.expect_error(format('UPDATE core.branches SET tenant_id = %L WHERE id = %L', :'B', :'A1'), 'I09 tenant_id cannot be changed');
COMMIT;

-- I10 composite FK: tenant A event cannot reference tenant B branch
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.expect_error(format($q$INSERT INTO core.outbox_messages (tenant_id, branch_id, aggregate_type, aggregate_id, event_type, event_version, payload)
  VALUES (%L, %L, 'x', core.uuid_v7(), 'finance.invoice.issued', 1, '{}')$q$, :'A', :'B1'), 'I10 composite FK blocks cross-tenant branch reference');
COMMIT;

-- I11 DELETE is not granted
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.expect_error('DELETE FROM core.branches', 'I11 runtime cannot DELETE branches');
COMMIT;

-- I12 runtime cannot create tenants
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.expect_error($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency) VALUES ('rogue', 'Rogue', 'Rogue', 'USD')$q$, 'I12 runtime cannot create tenants');
SELECT tt.assert(count(*) = 1 AND bool_and(id = :'A'::uuid), 'I12b runtime sees only its own tenant row') FROM core.tenants;
COMMIT;

-- I13 malformed context fails loudly rather than matching anything
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT set_config('app.tenant_id', 'not-a-uuid', true);
SELECT tt.expect_error('SELECT count(*) FROM core.branches', 'I13 malformed tenant id raises an error');
COMMIT;

-- I14 platform_admin is the explicit cross-tenant path
BEGIN;
SET LOCAL ROLE platform_admin;
SELECT tt.assert(count(*) = 3, 'I14a platform_admin sees all 3 branches') FROM core.branches;
SELECT tt.assert(count(*) = 2, 'I14b platform_admin sees both tenants') FROM core.tenants;
COMMIT;

-- I15 set_tenant(NULL) is rejected
BEGIN;
SET LOCAL ROLE app_runtime;
SELECT tt.expect_error('SELECT core.set_tenant(NULL)', 'I15 set_tenant(NULL) is rejected');
COMMIT;

-- I16 two tenants alternating on the same connection never see each other's data
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.branches WHERE tenant_id <> :'A'::uuid), 'I16a round 1: A sees no B rows') ; COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.branches WHERE tenant_id <> :'B'::uuid), 'I16b round 2: B sees no A rows') ; COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.branches WHERE tenant_id <> :'A'::uuid), 'I16c round 3: A again, still no B rows') ; COMMIT;
