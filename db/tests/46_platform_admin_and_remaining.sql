-- 46_platform_admin_and_remaining.sql: objects that had no named test (gate item PG-05 criterion 4):
-- platform_admin policies and grants, runtime grants on outbox and registry, relay grant on registry,
-- touch/immutability triggers on tenants, sequence_counters and outbox, and the registry primary key.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'

-- committed fixtures (superuser bypasses RLS)
INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES (:'A', 'SYSTEM', 'ck.fixture', 't');
INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES (:'A', 'ck46', 'ck46-key-0001', 'h');
INSERT INTO core.inbox_messages (tenant_id, consumer, event_id) VALUES (:'A', 'ck46', core.uuid_v7());
INSERT INTO core.outbox_messages (id, tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload)
  VALUES ('00000000-0000-7000-8000-0000000000f1', :'A', 'x', core.uuid_v7(), 'finance.invoice.issued', 1, '{}');
INSERT INTO core.sequence_counters (tenant_id, series, last_value) VALUES (:'A', 'ck46.series', 5);

-- platform_admin: no tenant context, still sees rows (its own policy), and holds exactly its grants
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.assert((SELECT count(*) FROM core.audit_log) >= 1, 'PA-audit_log platform_admin reads audit_log without tenant context');
INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES ('00000000-0000-7000-8000-00000000000a', 'PLATFORM_ADMIN', 'ck.admin', 't');
SELECT tt.assert(true, 'PA-audit_log platform_admin can append to audit_log');
SELECT tt.expect_error('DELETE FROM core.audit_log', 'PA-audit_log platform_admin cannot delete audit_log');
SELECT tt.assert((SELECT count(*) FROM core.idempotency_keys) >= 1, 'PA-idempotency_keys platform_admin reads idempotency_keys');
SELECT tt.assert((SELECT count(*) FROM core.inbox_messages) >= 1, 'PA-inbox_messages platform_admin reads inbox_messages');
SELECT tt.assert((SELECT count(*) FROM core.outbox_messages) >= 1, 'PA-outbox_messages platform_admin reads outbox_messages');
SELECT tt.assert((SELECT count(*) FROM core.sequence_counters) >= 1, 'PA-sequence_counters platform_admin reads sequence_counters');
UPDATE core.sequence_counters SET last_value = last_value + 1 WHERE series = 'ck46.series';
SELECT tt.assert(true, 'PA-sequence_counters platform_admin can update sequence_counters');
SELECT tt.assert((SELECT count(*) FROM core.domain_event_registry) >= 1, 'PA-domain_event_registry platform_admin reads the event registry');
ROLLBACK;

-- app_runtime on outbox: INSERT and SELECT only; on the registry: SELECT only
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.outbox_messages (tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload)
  VALUES (:'A', 'x', core.uuid_v7(), 'finance.invoice.issued', 1, '{"rt":1}');
SELECT tt.assert((SELECT count(*) FROM core.outbox_messages WHERE payload = '{"rt":1}') = 1, 'GR-outbox runtime can insert and read its own outbox row');
SELECT tt.expect_error('UPDATE core.outbox_messages SET attempts = 1', 'GR-outbox runtime cannot update outbox rows');
SELECT tt.assert((SELECT count(*) FROM core.domain_event_registry) >= 1, 'GR-registry runtime can read the event registry');
SELECT tt.expect_error($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('gr.reg.one', 1, 'D01')$q$, 'GR-registry runtime cannot write the event registry');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_relay;
SELECT tt.assert((SELECT count(*) FROM core.domain_event_registry) >= 1, 'GR-registry-relay relay can read the event registry');
SELECT tt.expect_error($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('gr.reg.two', 1, 'D01')$q$, 'GR-registry-relay relay cannot write the event registry');
ROLLBACK;

-- triggers that no earlier test exercised (superuser; the trigger overrides or forbids)
UPDATE core.tenants SET name_en = 'ck46 touch', updated_at = '2000-01-01' WHERE id = :'A';
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.tenants WHERE id = :'A'), 'TR-tenants_touch updated_at is maintained by the trigger, not the caller');
UPDATE core.sequence_counters SET last_value = last_value + 1, updated_at = '2000-01-01' WHERE series = 'ck46.series';
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.sequence_counters WHERE series = 'ck46.series'), 'TR-sequence_counters_touch updated_at is maintained by the trigger');
SELECT tt.expect_error(format($q$UPDATE core.outbox_messages SET tenant_id = %L WHERE id = '00000000-0000-7000-8000-0000000000f1'$q$, :'B'),
  'TR-outbox_tenant_immutable tenant_id of an outbox row cannot change');

-- registry primary key (event_type, version)
DO $$
BEGIN
  BEGIN
    INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('ck.pk.test', 1, 'D01');
    INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('ck.pk.test', 1, 'D01');
    RAISE EXCEPTION 'TEST FAILED (expected a unique violation, got none): PK-registry duplicate (event_type, version)';
  EXCEPTION WHEN unique_violation THEN
    RAISE NOTICE 'PASS: PK-registry duplicate (event_type, version) is rejected by the primary key';
  END;
END $$;
