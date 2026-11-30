-- 45_check_constraints.sql: every CHECK constraint in schema core is violated on purpose, and the error must name
-- exactly that constraint (so a failure caused by NOT NULL, a key or another CHECK does not count).
-- Gate item PG-05 criterion 4: each unmodelled CHECK is covered by a named test (ids CK-<constraint>).
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'

CREATE OR REPLACE FUNCTION tt.expect_constraint(p_sql text, p_constraint text, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE got text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION 'TEST FAILED (expected a violation, got none): %', p_msg;
  EXCEPTION
    WHEN check_violation THEN
      GET STACKED DIAGNOSTICS got = CONSTRAINT_NAME;
      IF got IS DISTINCT FROM p_constraint THEN
        RAISE EXCEPTION 'TEST FAILED (violated % instead of %): %', got, p_constraint, p_msg;
      END IF;
      RAISE NOTICE 'PASS: %', p_msg;
  END;
END $$;
GRANT EXECUTE ON FUNCTION tt.expect_constraint(text, text, text) TO PUBLIC;

-- branches (tenant A exists from the isolation fixtures)
SELECT tt.expect_constraint($q$INSERT INTO core.branches (tenant_id, code, timezone, functional_currency) VALUES ('00000000-0000-7000-8000-00000000000a','CK1','Africa/Cairo','EGP')$q$,
  'branches_check', 'CK-branches_check branch needs an Arabic or English name');
SELECT tt.expect_constraint($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency) VALUES ('00000000-0000-7000-8000-00000000000a','bad code','x','Africa/Cairo','EGP')$q$,
  'branches_code_check', 'CK-branches_code_check branch code must match ^[A-Z0-9_-]{1,32}$');
SELECT tt.expect_constraint($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency, default_language) VALUES ('00000000-0000-7000-8000-00000000000a','CK3','x','Africa/Cairo','EGP','fr')$q$,
  'branches_default_language_check', 'CK-branches_default_language_check only ar or en');
SELECT tt.expect_constraint($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency) VALUES ('00000000-0000-7000-8000-00000000000a','CK4','x','Africa/Cairo','egp')$q$,
  'branches_functional_currency_check', 'CK-branches_functional_currency_check three upper-case letters');
SELECT tt.expect_constraint($q$INSERT INTO core.branches (tenant_id, code, name_en, timezone, functional_currency, status) VALUES ('00000000-0000-7000-8000-00000000000a','CK5','x','Africa/Cairo','EGP','OPEN')$q$,
  'branches_status_check', 'CK-branches_status_check status must be ACTIVE or CLOSED');

-- tenants
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, reporting_currency) VALUES ('ck-t1','L','EGP')$q$,
  'tenants_check', 'CK-tenants_check tenant needs an Arabic or English name');
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency, default_language) VALUES ('ck-t2','L','x','EGP','fr')$q$,
  'tenants_default_language_check', 'CK-tenants_default_language_check only ar or en');
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency) VALUES ('ck-t3','   ','x','EGP')$q$,
  'tenants_legal_name_check', 'CK-tenants_legal_name_check legal name not blank');
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency) VALUES ('ck-t4','L','x','usd')$q$,
  'tenants_reporting_currency_check', 'CK-tenants_reporting_currency_check three upper-case letters');
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency) VALUES ('Bad_Slug','L','x','EGP')$q$,
  'tenants_slug_check', 'CK-tenants_slug_check slug format');
SELECT tt.expect_constraint($q$INSERT INTO core.tenants (slug, legal_name, name_en, reporting_currency, status) VALUES ('ck-t6','L','x','EGP','DEAD')$q$,
  'tenants_status_check', 'CK-tenants_status_check status vocabulary');

-- audit_log
SELECT tt.expect_constraint($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES ('00000000-0000-7000-8000-00000000000a','USER','X','t')$q$,
  'audit_log_action_check', 'CK-audit_log_action_check action format');
SELECT tt.expect_constraint($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES ('00000000-0000-7000-8000-00000000000a','ROBOT','a.bb','t')$q$,
  'audit_log_actor_type_check', 'CK-audit_log_actor_type_check actor type vocabulary');

-- domain_event_registry
SELECT tt.expect_constraint($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('BadType', 1, 'D01')$q$,
  'domain_event_registry_event_type_check', 'CK-domain_event_registry_event_type_check event type format');
SELECT tt.expect_constraint($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('ck.reg.two', 1, 'D99')$q$,
  'domain_event_registry_owner_domain_check', 'CK-domain_event_registry_owner_domain_check owner D01..D24');
SELECT tt.expect_constraint($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain, schema_status) VALUES ('ck.reg.three', 1, 'D01', 'X')$q$,
  'domain_event_registry_schema_status_check', 'CK-domain_event_registry_schema_status_check status vocabulary');
SELECT tt.expect_constraint($q$INSERT INTO core.domain_event_registry (event_type, version, owner_domain) VALUES ('ck.reg.four', 0, 'D01')$q$,
  'domain_event_registry_version_check', 'CK-domain_event_registry_version_check version >= 1');

-- idempotency_keys
SELECT tt.expect_constraint($q$INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES ('00000000-0000-7000-8000-00000000000a','ck.scope','short','h')$q$,
  'idempotency_keys_key_check', 'CK-idempotency_keys_key_check key length 8..200');
SELECT tt.expect_constraint($q$INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash) VALUES ('00000000-0000-7000-8000-00000000000a','','ck-key-00001','h')$q$,
  'idempotency_keys_scope_check', 'CK-idempotency_keys_scope_check scope length 1..120');
SELECT tt.expect_constraint($q$INSERT INTO core.idempotency_keys (tenant_id, scope, key, request_hash, status) VALUES ('00000000-0000-7000-8000-00000000000a','ck.scope','ck-key-00002','h','DONE')$q$,
  'idempotency_keys_status_check', 'CK-idempotency_keys_status_check status vocabulary');

-- inbox_messages
SELECT tt.expect_constraint($q$INSERT INTO core.inbox_messages (tenant_id, consumer, event_id) VALUES ('00000000-0000-7000-8000-00000000000a','',core.uuid_v7())$q$,
  'inbox_messages_consumer_check', 'CK-inbox_messages_consumer_check consumer length 1..120');

-- outbox_messages
SELECT tt.expect_constraint($q$INSERT INTO core.outbox_messages (tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload, attempts) VALUES ('00000000-0000-7000-8000-00000000000a','x',core.uuid_v7(),'finance.invoice.issued',1,'{}',-1)$q$,
  'outbox_messages_attempts_check', 'CK-outbox_messages_attempts_check attempts >= 0');
SELECT tt.expect_constraint($q$INSERT INTO core.outbox_messages (tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload) VALUES ('00000000-0000-7000-8000-00000000000a','x',core.uuid_v7(),'Bad',1,'{}')$q$,
  'outbox_messages_event_type_check', 'CK-outbox_messages_event_type_check event type format');
SELECT tt.expect_constraint($q$INSERT INTO core.outbox_messages (tenant_id, aggregate_type, aggregate_id, event_type, event_version, payload) VALUES ('00000000-0000-7000-8000-00000000000a','x',core.uuid_v7(),'finance.invoice.issued',0,'{}')$q$,
  'outbox_messages_event_version_check', 'CK-outbox_messages_event_version_check version >= 1');

-- sequence_counters
SELECT tt.expect_constraint($q$INSERT INTO core.sequence_counters (tenant_id, series, last_value) VALUES ('00000000-0000-7000-8000-00000000000a','ck.series',-1)$q$,
  'sequence_counters_last_value_check', 'CK-sequence_counters_last_value_check last_value >= 0');
SELECT tt.expect_constraint($q$INSERT INTO core.sequence_counters (tenant_id, series) VALUES ('00000000-0000-7000-8000-00000000000a','BAD SERIES')$q$,
  'sequence_counters_series_check', 'CK-sequence_counters_series_check series format');
