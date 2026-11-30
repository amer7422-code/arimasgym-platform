-- 30_kernel.sql: uuid v7, sequences, inbox, idempotency, audit immutability, validation
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'

-- K01 uuid v7: version nibble 7, RFC variant, time-ordered prefix
SELECT tt.assert(substr(core.uuid_v7()::text, 15, 1) = '7' AND substr(core.uuid_v7()::text, 20, 1) IN ('8','9','a','b'),
  'K01a uuid_v7 has version 7 and RFC 4122 variant');
SELECT tt.assert(
  (SELECT bool_and(pfx >= lag_pfx) FROM (
     SELECT substr(replace(u::text, '-', ''), 1, 12) AS pfx,
            lag(substr(replace(u::text, '-', ''), 1, 12)) OVER (ORDER BY g) AS lag_pfx
       FROM (SELECT core.uuid_v7() AS u, g FROM generate_series(1, 3000) g) s) t
    WHERE lag_pfx IS NOT NULL),
  'K01b 3000 generated uuid_v7 values have a non-decreasing time prefix');
SELECT tt.assert((SELECT count(DISTINCT core.uuid_v7()) FROM generate_series(1, 3000)) = 3000, 'K01c 3000 uuid_v7 values are distinct');

-- K02 per-tenant sequences: independent, gapless across rollback, require context
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.next_sequence('invoice.main') = 1, 'K02a tenant A first number is 1');
SELECT tt.assert(core.next_sequence('invoice.main') = 2, 'K02b tenant A second number is 2');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert(core.next_sequence('invoice.main') = 1, 'K02c tenant B has its own independent series');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.next_sequence('invoice.main') = 3, 'K02d tenant A takes 3 inside a transaction that will roll back');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.next_sequence('invoice.main') = 3, 'K02e after ROLLBACK the number 3 is reused (no gap)');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_error($q$SELECT core.next_sequence('invoice.main')$q$, 'K02f next_sequence without tenant context fails');
COMMIT;

-- K03 inbox deduplication
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.inbox_messages (tenant_id, consumer, event_id) VALUES (:'A', 'ledger-poster', '00000000-0000-7000-8000-0000000000f1');
SELECT tt.expect_error(format($q$INSERT INTO core.inbox_messages (tenant_id, consumer, event_id) VALUES (%L, 'ledger-poster', '00000000-0000-7000-8000-0000000000f1')$q$, :'A'),
  'K03a duplicate (consumer, event_id) is rejected');
WITH i AS (INSERT INTO core.inbox_messages (tenant_id, consumer, event_id)
           VALUES (:'A', 'ledger-poster', '00000000-0000-7000-8000-0000000000f1') ON CONFLICT DO NOTHING RETURNING 1)
SELECT tt.assert(count(*) = 0, 'K03b ON CONFLICT DO NOTHING reports "already processed" (0 rows)') FROM i;
INSERT INTO core.inbox_messages (tenant_id, consumer, event_id) VALUES (:'A', 'notifier', '00000000-0000-7000-8000-0000000000f1');
SELECT tt.assert(true, 'K03c a different consumer may process the same event');
COMMIT;

-- K04 idempotency keys
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES (:'A', 'payments.capture', 'client-key-0001', 'h1');
SELECT tt.expect_error(format($q$INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES (%L, 'payments.capture', 'client-key-0001', 'h2')$q$, :'A'),
  'K04a same tenant+scope+key cannot be inserted twice');
SELECT tt.expect_error(format($q$INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES (%L, 'payments.capture', 'short', 'h')$q$, :'A'),
  'K04b too-short idempotency key is rejected');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES (:'B', 'payments.capture', 'client-key-0001', 'h1');
SELECT tt.assert(true, 'K04c the same key under another tenant is independent');
COMMIT;

-- K05 audit log is append-only for everyone
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type, details) VALUES (:'A', 'SYSTEM', 'tenant.created', 'tenant', '{"k":1}');
SELECT tt.assert(count(*) = 1, 'K05a runtime can append an audit entry') FROM core.audit_log;
SELECT tt.expect_error($q$UPDATE core.audit_log SET action = 'tampered.xx'$q$, 'K05b runtime cannot UPDATE audit_log');
SELECT tt.expect_error('DELETE FROM core.audit_log', 'K05c runtime cannot DELETE audit_log');
COMMIT;
SELECT tt.expect_error($q$UPDATE core.audit_log SET action = 'tampered.xx'$q$, 'K05d even a superuser UPDATE is blocked by trigger');
SELECT tt.expect_error('DELETE FROM core.audit_log', 'K05e even a superuser DELETE is blocked by trigger');
SELECT tt.expect_error('TRUNCATE core.audit_log', 'K05f even a superuser TRUNCATE is blocked by trigger');

-- K06 validation constraints
SELECT tt.expect_error($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
  VALUES ('00000000-0000-7000-8000-00000000000a', 'Z1', 'Bad TZ', 'Mars/Olympus', 'EGP')$q$, 'K06a unknown IANA timezone rejected');
SELECT tt.expect_error($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
  VALUES ('00000000-0000-7000-8000-00000000000a', 'Z2', 'Bad Cur', 'Africa/Cairo', 'egp')$q$, 'K06b lowercase currency rejected');
SELECT tt.expect_error($q$INSERT INTO core.branches (tenant_id, code, timezone, functional_currency)
  VALUES ('00000000-0000-7000-8000-00000000000a', 'Z3', 'Africa/Cairo', 'EGP')$q$, 'K06c a branch needs an Arabic or English name');
SELECT tt.expect_error($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
  VALUES ('00000000-0000-7000-8000-00000000000a', 'A1', 'Dup code', 'Africa/Cairo', 'EGP')$q$, 'K06d branch code is unique per tenant');
SELECT tt.expect_error($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('x.y.z', 1, 'D99')$q$, 'K06e event owner must be a real domain code (D01..D24)');
SELECT tt.assert((SELECT count(*) FROM core.domain_event_registry) = 14, 'K06f 14 events seeded from deliverable B');

-- K07 the same branch code is allowed in different tenants
INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency)
VALUES ('00000000-0000-7000-8000-00000000000b', 'A1', 'B uses code A1', 'Asia/Riyadh', 'SAR');
SELECT tt.assert(true, 'K07 branch code uniqueness is per tenant, not global');

-- K08 updated_at is maintained
SELECT pg_sleep(0.01);
UPDATE core.branches SET name_en = 'A Main v2' WHERE id = :'A1';
SELECT tt.assert((SELECT updated_at > created_at FROM core.branches WHERE id = :'A1'), 'K08 updated_at advances on update');
