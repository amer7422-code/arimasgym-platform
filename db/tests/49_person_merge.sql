-- 49_person_merge.sql: Phase 1C dose 1C-4 (owner authorisation of 2026-12-01): person.merge, the three-person merge operation,
-- the relationship registry and the controlled unmerge. Ids PM-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
-- Real rows, real triggers, real roles (app_runtime, platform_admin). Every block rolls back. Fixture tables (zz_*) live inside the rolled-back
-- transactions only: they stand in for the future domain tables (they are NOT existing tables of the product) so that the registry classes
-- REPOINTABLE / FINANCIAL_SPECIAL / CLINICAL_SENSITIVE / IMMUTABLE_HISTORICAL can be exercised before those domains exist.
-- Uses the committed fixtures of 48_authorization.sql and 49_person_consent.sql (users M1..M5, MB; custom role R_MC holding person.merge).
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set OWNB '00000000-0000-7000-8000-0000000f0b01'
\set ACC  '00000000-0000-7000-8000-0000000f0a05'
\set INV  '00000000-0000-7000-8000-0000000f0a09'
\set M1 '00000000-0000-7000-8000-0000000f0a21'
\set M2 '00000000-0000-7000-8000-0000000f0a22'
\set M3 '00000000-0000-7000-8000-0000000f0a23'
\set M4 '00000000-0000-7000-8000-0000000f0a24'
\set M5 '00000000-0000-7000-8000-0000000f0a25'
\set MB '00000000-0000-7000-8000-0000000f0a26'
\set S  '00000000-0000-7000-8000-0000000c1001'
\set T  '00000000-0000-7000-8000-0000000c1002'
\set O  '00000000-0000-7000-8000-0000000c1003'
\set U  '00000000-0000-7000-8000-0000000c1004'
\set ZA1 '00000000-0000-7000-8000-0000000c1a01'
\set ZA2 '00000000-0000-7000-8000-0000000c1a02'
\set ZA3 '00000000-0000-7000-8000-0000000c1a03'
\set ZB1 '00000000-0000-7000-8000-0000000c1b01'
\set ZI1 '00000000-0000-7000-8000-0000000c1c01'
\set ZC1 '00000000-0000-7000-8000-0000000c1d01'
\set ZH1 '00000000-0000-7000-8000-0000000c1e01'
\set QB1 '00000000-0000-7000-8000-0000000c2b01'
\set QB2 '00000000-0000-7000-8000-0000000c2b02'
\set UB1 '00000000-0000-7000-8000-0000000f0b21'
\set UB2 '00000000-0000-7000-8000-0000000f0b22'
\set UB3 '00000000-0000-7000-8000-0000000f0b23'

-- ================================================================ helpers (committed; they create nothing outside the calling transaction)
-- Stand-ins for future domain tables, one per registry class, plus a poisonable second REPOINTABLE table to prove atomic rollback.
CREATE OR REPLACE FUNCTION tt.person_fixture_tables() RETURNS void
LANGUAGE plpgsql AS $fn$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['zz_activity','zz_activity2','zz_invoice','zz_clinical','zz_history'] LOOP
    EXECUTE format('CREATE TABLE core.%I (id uuid PRIMARY KEY DEFAULT core.uuid_v7(), tenant_id uuid NOT NULL REFERENCES core.tenants(id), person_id uuid NOT NULL, note text NOT NULL DEFAULT ''x'', FOREIGN KEY (tenant_id, person_id) REFERENCES core.persons (tenant_id, id))', t);
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
    EXECUTE format('GRANT SELECT, INSERT ON core.%I TO app_runtime', t);
    EXECUTE format('GRANT UPDATE (person_id, note) ON core.%I TO app_runtime', t);
  END LOOP;
  EXECUTE $b$CREATE FUNCTION core.zz_poison() RETURNS trigger LANGUAGE plpgsql AS $x$
    BEGIN
      IF NEW.note = 'poison' AND NEW.person_id IS DISTINCT FROM OLD.person_id THEN
        RAISE EXCEPTION 'poisoned row' USING ERRCODE = 'XX001';
      END IF;
      RETURN NEW;
    END $x$$b$;
  EXECUTE 'CREATE TRIGGER zz_poison BEFORE UPDATE ON core.zz_activity2 FOR EACH ROW EXECUTE FUNCTION core.zz_poison()';
  INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES
    ('core', 'zz_activity',  'person_id', 'REPOINTABLE',          'Test stand-in: operational rows follow the survivor.'),
    ('core', 'zz_activity2', 'person_id', 'REPOINTABLE',          'Test stand-in: second operational table, can be poisoned.'),
    ('core', 'zz_invoice',   'person_id', 'FINANCIAL_SPECIAL',    'Test stand-in: money records never move.'),
    ('core', 'zz_clinical',  'person_id', 'CLINICAL_SENSITIVE',   'Test stand-in: clinical records never move.'),
    ('core', 'zz_history',   'person_id', 'IMMUTABLE_HISTORICAL', 'Test stand-in: history keeps naming the original person.');
END $fn$;

-- Tenant A: persons S (to be merged away), T (survivor), O (other), U (another); rows on every stand-in table; three consent records of S.
-- Call it as superuser inside a transaction, after tt.person_fixture_tables().
CREATE OR REPLACE FUNCTION tt.person_scenario() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  PERFORM core.set_tenant('00000000-0000-7000-8000-00000000000a');
  INSERT INTO core.persons (id, tenant_id, display_name, phone_e164) VALUES
    ('00000000-0000-7000-8000-0000000c1001', '00000000-0000-7000-8000-00000000000a', 'Source', '+249933333333'),
    ('00000000-0000-7000-8000-0000000c1002', '00000000-0000-7000-8000-00000000000a', 'Target', '+249944444444'),
    ('00000000-0000-7000-8000-0000000c1003', '00000000-0000-7000-8000-00000000000a', 'Other',  '+249955555555'),
    ('00000000-0000-7000-8000-0000000c1004', '00000000-0000-7000-8000-00000000000a', 'Another', NULL);
  INSERT INTO core.zz_activity (id, tenant_id, person_id) VALUES
    ('00000000-0000-7000-8000-0000000c1a01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001'),
    ('00000000-0000-7000-8000-0000000c1a02', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001'),
    ('00000000-0000-7000-8000-0000000c1a03', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1003');
  INSERT INTO core.zz_activity2 (id, tenant_id, person_id) VALUES ('00000000-0000-7000-8000-0000000c1b01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001');
  INSERT INTO core.zz_invoice (id, tenant_id, person_id)   VALUES ('00000000-0000-7000-8000-0000000c1c01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001');
  INSERT INTO core.zz_clinical (id, tenant_id, person_id)  VALUES ('00000000-0000-7000-8000-0000000c1d01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001');
  INSERT INTO core.zz_history (id, tenant_id, person_id)   VALUES ('00000000-0000-7000-8000-0000000c1e01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001');
  INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by) VALUES
    ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001', 'marketing_messages', 'GRANTED',   '2026-12-01 10:00+00', '00000000-0000-7000-8000-0000000f0a01'),
    ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001', 'clinical_data_sharing', 'GRANTED', '2026-12-01 10:05+00', '00000000-0000-7000-8000-0000000f0a01'),
    ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000c1001', 'photo_use', 'WITHDRAWN',            '2026-12-01 10:10+00', '00000000-0000-7000-8000-0000000f0a01');
END $fn$;
GRANT EXECUTE ON FUNCTION tt.person_fixture_tables(), tt.person_scenario() TO PUBLIC;

-- ================================================================ PM-01 person.merge: explicit, never inferred, never automatic
SELECT tt.assert((SELECT sensitive FROM core.permissions WHERE code = 'person.merge') IS TRUE, 'PM-01a person.merge exists in the catalogue and is SENSITIVE');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions rp JOIN core.roles r ON r.tenant_id = rp.tenant_id AND r.id = rp.role_id WHERE rp.permission_code = 'person.merge' AND r.kind = 'SYSTEM') = 0, 'PM-01b no SYSTEM role of any tenant holds person.merge, although tenant A''s ceiling allows it (the owner seed excludes it)');
SELECT tt.assert((SELECT count(*) FROM core.tenant_permissions WHERE permission_code = 'person.merge' AND tenant_id = :'A') = 1 AND (SELECT count(*) FROM core.tenant_permissions WHERE permission_code = 'person.merge' AND tenant_id = :'B') = 0, 'PM-01c person.merge is inside tenant A''s ceiling only because the platform put it there; tenant B''s ceiling has none');
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'person.merge') AND NOT core.has_permission(:'ACC', 'person.merge') AND NOT core.has_permission(:'M5', 'person.merge') AND NOT core.has_permission(:'INV', 'person.merge'), 'PM-01d the tenant owner, the accountant, an ACTIVE staff user with other roles and an INVITED user do not hold person.merge');
SELECT tt.assert(core.has_permission(:'M1', 'person.merge') AND core.has_permission(:'M4', 'person.merge'), 'PM-01e M1 and M4 hold it through the explicitly configured custom role (whole tenant)');
SELECT tt.assert(NOT core.has_permission(:'MB', 'person.merge') AND NOT core.has_permission(:'MB', 'person.merge', NULL) AND core.has_permission(:'MB', 'person.merge', :'A1'), 'PM-01f a branch-scoped assignment holds it for that branch only and never for the whole tenant (scope is enforced)');
SELECT tt.assert(NOT core.has_permission(:'OWNB', 'person.merge'), 'PM-01g a user of another tenant does not hold it here');
ROLLBACK;
BEGIN;
INSERT INTO core.roles (id, tenant_id, kind, name_en, sensitive) VALUES ('00000000-0000-7000-8000-0000000b0c11', :'A', 'CUSTOM', 'Blank custom role', true);
SELECT tt.assert((SELECT count(*) FROM core.role_permissions WHERE role_id = '00000000-0000-7000-8000-0000000b0c11') = 0, 'PM-01h a new custom role holds no permission, person.merge included: nothing grants it automatically');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, (SELECT id FROM core.roles WHERE tenant_id = %L AND system_key = 'owner'), 'person.merge')$q$, :'B', :'B'), '23503', 'PM-01i a role cannot hold person.merge unless the tenant ceiling contains it (tenant B)');
INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (:'A', '00000000-0000-7000-8000-0000000b0c11', 'person.merge');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions WHERE role_id = '00000000-0000-7000-8000-0000000b0c11' AND permission_code = 'person.merge') = 1, 'PM-01j control: tenant A may hold it in a sensitive custom role (the explicit configuration path) because the platform put it in the ceiling');
ROLLBACK;
BEGIN;
-- a NON-sensitive custom role cannot carry a sensitive permission
INSERT INTO core.roles (id, tenant_id, kind, name_en, sensitive) VALUES ('00000000-0000-7000-8000-0000000b0c12', :'A', 'CUSTOM', 'Plain custom role', false);
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, '00000000-0000-7000-8000-0000000b0c12', 'person.merge')$q$, :'A'), '23000', 'PM-01k a sensitive permission needs a sensitive role: a plain custom role cannot carry person.merge');
ROLLBACK;

-- ================================================================ PM-02 separation of duties: proposer, approver and executor are three different people
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'sod tests: S into T', 'key-pm-02-op-0001') AS op \gset
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '23000', '%approver must differ from the proposer%', 'PM-02a the proposer cannot approve their own proposal');
SELECT core.set_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '42501', 'PM-02b an ACTIVE staff user without person.merge cannot approve');
SELECT core.set_actor(:'M2');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%only an APPROVED operation can be executed%', 'PM-02c an operation that is not approved cannot be executed');
SELECT core.person_merge_approve(:'op');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%executor must differ from the proposer and the approver%', 'PM-02d the approver cannot execute');
SELECT core.set_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%executor must differ from the proposer and the approver%', 'PM-02e the proposer cannot execute');
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '23000', '%only a PROPOSED operation can be approved%', 'PM-02e2 an approved operation cannot be approved again by someone else (no second approval path)');
SELECT core.set_actor(:'MB');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '42501', 'PM-02f an executor holding person.merge for one branch only cannot execute (whole tenant needed)');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'APPROVED' AND (SELECT count(*) FROM core.person_merges) = 0, 'PM-02g every refused step left both persons ACTIVE, the operation APPROVED and no merge record');
-- the actor is the session actor: a column naming someone else is refused, with or without the permission
SELECT core.set_actor(:'M3');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_operations SET status = 'EXECUTED', executed_by = %L WHERE id = %L$q$, :'M4', :'op'), '42501', 'PM-02h an executor column naming someone other than the session actor is refused');
SELECT tt.assert(core.person_merge_execute(:'op') = 'EXECUTED', 'PM-02i M1 proposed, M2 approved, M3 executed: three different people execute the exact approved operation');
SELECT tt.assert((SELECT proposed_by FROM core.person_merge_operations WHERE id = :'op') = :'M1' AND (SELECT approved_by FROM core.person_merge_operations WHERE id = :'op') = :'M2' AND (SELECT executed_by FROM core.person_merge_operations WHERE id = :'op') = :'M3', 'PM-02j the operation records proposer, approver and executor');
ROLLBACK;
-- the CHECK constraints stand behind the triggers: each equality has its own named constraint (guards off in this block, so the CHECK is what refuses)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL session_replication_role = replica;
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint) VALUES (%L, %L, %L, 'x reason', 'key-pm-02k-00001', 'APPROVED', %L, %L, 'f')$q$, :'A', :'S', :'T', :'M1', :'M1'), 'person_merge_ops_sod_proposer_approver_check', 'PM-02k CHECK: the approver cannot be the proposer');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, 'x reason', 'key-pm-02l-00001', 'APPROVED', %L, %L, 'f', %L)$q$, :'A', :'S', :'T', :'M1', :'M2', :'M2'), 'person_merge_ops_sod_approver_executor_check', 'PM-02l CHECK: the executor cannot be the approver');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, 'x reason', 'key-pm-02m-00001', 'APPROVED', %L, %L, 'f', %L)$q$, :'A', :'S', :'T', :'M1', :'M2', :'M1'), 'person_merge_ops_sod_proposer_executor_check', 'PM-02m CHECK: the executor cannot be the proposer');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, 'x reason', 'key-pm-02n-00001', %L)$q$, :'A', :'S', :'S', :'M1'), 'person_merge_ops_distinct_check', 'PM-02n CHECK: source and target are different persons');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by) VALUES (%L, %L, %L, 'x reason', 'key-pm-02o-00001', 'APPROVED', %L, %L)$q$, :'A', :'S', :'T', :'M1', :'M2'), 'person_merge_ops_state_check', 'PM-02o CHECK: an APPROVED operation carries its approval fingerprint');
SELECT tt.expect_error(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by) VALUES (%L, %L, %L, 'x reason', 'key-pm-02p-00001', 'DONE', %L)$q$, :'A', :'S', :'T', :'M1'), 'PM-02p CHECK: an unknown status is refused (status and state checks)');
ROLLBACK;

-- ================================================================ PM-03 any material change after the approval invalidates it
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'change after approval (target)', 'key-pm-03-op-0001') AS op1 \gset
SELECT core.set_actor(:'M2');
SELECT core.person_merge_approve(:'op1');
UPDATE core.persons SET display_name = 'Target renamed' WHERE id = :'T';
SELECT core.set_actor(:'M3');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (%L, %L, %L, %L, 'direct record after a change')$q$, :'A', :'T', :'S', :'M3'), '23000', '%changed after the approval%', 'PM-03a a merge record cannot be written for an approval that predates a change of the target');
SELECT tt.assert(core.person_merge_execute(:'op1') = 'INVALIDATED', 'PM-03b executing an approval that predates a change of the target returns INVALIDATED');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op1') = 'INVALIDATED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT count(*) FROM core.person_merges) = 0 AND (SELECT count(*) FROM core.person_merge_relationships) = 0, 'PM-03c nothing was merged, nothing was moved, and the operation is INVALIDATED');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.merge_invalidated' AND details->>'operation_id' = :'op1') = 1, 'PM-03d the invalidation is audited');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op1'), '23000', '%only an APPROVED operation can be executed%', 'PM-03e an INVALIDATED operation can never be executed (final)');
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op1'), '23000', '%only a PROPOSED operation can be approved%', 'PM-03f an INVALIDATED operation can never be approved again');
-- the same change on the SOURCE
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'change after approval (source)', 'key-pm-03-op-0002') AS op2 \gset
SELECT core.set_actor(:'M2');
SELECT core.person_merge_approve(:'op2');
UPDATE core.persons SET email = 'changed@example.test' WHERE id = :'S';
SELECT core.set_actor(:'M3');
SELECT tt.assert(core.person_merge_execute(:'op2') = 'INVALIDATED', 'PM-03g a change of the SOURCE person after the approval invalidates it too');
-- a fresh proposal and approval over the changed persons works
SELECT tt.merge(:'T', :'S', 'merge after re-approval', :'M1', :'M2', :'M3') AS op3 \gset
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op3') = 'EXECUTED', 'PM-03h a new proposal approved after the change executes normally');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
-- the approval also stops when the operation is changed: source, target, reason and proposer are immutable
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'operation immutability', 'key-pm-03-op-0003') AS op4 \gset
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_operations SET target_person_id = %L WHERE id = %L$q$, :'U', :'op4'), '42501', 'PM-03i the runtime has no privilege to change the target of an operation');
RESET ROLE;
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET target_person_id = %L WHERE id = %L$q$, :'U', :'op4'), '23000', '%never change%', 'PM-03j even the table owner path is stopped: source, target and reason never change (trigger)');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET reason = 'a different reason' WHERE id = %L$q$, :'op4'), '23000', '%never change%', 'PM-03k the reason of an operation never changes');
SELECT tt.expect_error(format($q$DELETE FROM core.person_merge_operations WHERE id = %L$q$, :'op4'), 'PM-03l an operation cannot be deleted (trigger), also for the table owner');
ALTER TABLE core.person_merge_operations DISABLE TRIGGER person_merge_operations_guard;
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET tenant_id = %L WHERE id = %L$q$, :'B', :'op4'), '23000', '%tenant_id is immutable%', 'PM-03m the tenant of an operation never changes (own trigger, checked with the workflow guard switched off)');
ROLLBACK;

-- ================================================================ PM-04 no cross-tenant merge, no cycles, no ambiguous chains
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario();
SET LOCAL session_replication_role = replica;
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'QB1', :'B', 'B person 1'), (:'QB2', :'B', 'B person 2');
INSERT INTO core.users (id, tenant_id, principal_type, email, status) VALUES (:'UB1', :'B', 'STAFF', 'pm-ub1@b.test', 'ACTIVE'), (:'UB2', :'B', 'STAFF', 'pm-ub2@b.test', 'ACTIVE'), (:'UB3', :'B', 'STAFF', 'pm-ub3@b.test', 'ACTIVE');
INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES (:'B', 'person.merge');
INSERT INTO core.roles (id, tenant_id, kind, name_en, sensitive) VALUES ('00000000-0000-7000-8000-0000000b0c21', :'B', 'CUSTOM', 'B merge clerk', true);
INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (:'B', '00000000-0000-7000-8000-0000000b0c21', 'person.merge');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES
  ('00000000-0000-7000-8000-0000000a5b21', :'B', :'UB1', '00000000-0000-7000-8000-0000000b0c21', 'TENANT', 'ACTIVE', :'OWNB', :'OWNB', now()),
  ('00000000-0000-7000-8000-0000000a5b22', :'B', :'UB2', '00000000-0000-7000-8000-0000000b0c21', 'TENANT', 'ACTIVE', :'OWNB', :'OWNB', now()),
  ('00000000-0000-7000-8000-0000000a5b23', :'B', :'UB3', '00000000-0000-7000-8000-0000000b0c21', 'TENANT', 'ACTIVE', :'OWNB', :'OWNB', now());
RESET session_replication_role;
SET LOCAL ROLE app_runtime;
-- cross-tenant
SELECT core.set_actor(:'M1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04a-00001')$q$, :'S', :'QB1'), '23000', 'PM-04a tenant A cannot merge its person into a person of tenant B (the other person is not visible and not valid)');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04b-00001')$q$, :'QB1', :'T'), '23000', 'PM-04b tenant A cannot merge a person of tenant B into its own person');
SELECT core.set_actor(:'UB1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04c-00001')$q$, :'S', :'T'), '42501', 'PM-04c a tenant B merge clerk acting in tenant A''s context holds no permission there');
SELECT core.set_tenant(:'B');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04d-00001')$q$, :'S', :'QB1'), '23000', 'PM-04d tenant B cannot take a person of tenant A as the source');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04e-00001')$q$, :'QB1', :'T'), '23000', 'PM-04e tenant B cannot take a person of tenant A as the survivor');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, 'smuggled', 'key-pm-04f-00001', %L)$q$, :'A', :'S', :'T', :'M1'), '42501', 'PM-04f tenant B context cannot write an operation row of tenant A (row-level security)');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_operations) = 0, 'PM-04g tenant B sees no operation of tenant A');
-- within tenant B the same flow works with three tenant B people (control for the refusals above)
SELECT tt.merge(:'QB2', :'QB1', 'tenant B merge', :'UB1', :'UB2', :'UB3');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'QB1') = 'MERGED', 'PM-04h control: tenant B merges its own two persons with its own three people');
SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_operations) = 0 AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE', 'PM-04i tenant A sees none of tenant B''s operations and its own persons are untouched');
ROLLBACK;

BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
-- chains and cycles: S merged into T first
SELECT tt.merge(:'T', :'S', 'S into T', :'M1', :'M2', :'M3') AS op1 \gset
SELECT core.set_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'T into O after S into T', 'key-pm-04j-00001')$q$, :'T', :'O'), '23000', '%ambiguous merge chain%', 'PM-04j a person that others were merged into cannot itself be merged away (no chains)');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cycle T into S', 'key-pm-04k-00001')$q$, :'T', :'S'), '23000', 'PM-04k a cycle (T into S after S into T) is refused');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'into a merged person', 'key-pm-04l-00001')$q$, :'O', :'S'), '23000', 'PM-04l nobody can be merged into a MERGED person');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'merged person again', 'key-pm-04m-00001')$q$, :'S', :'O'), '23000', 'PM-04m a MERGED person cannot be merged again (S into O after S into T)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET merged_into = %L WHERE id = %L$q$, :'S', :'T'), '23514', 'PM-04n the survivor cannot be pointed back at its merged person by a direct update (cycle)');
SELECT tt.assert((SELECT count(*) FROM core.persons WHERE status = 'MERGED') = 1 AND (SELECT count(*) FROM core.person_merges) = 1, 'PM-04o after all the refusals exactly one merge exists');
ROLLBACK;

BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
-- an overlapping chain is caught when it is EXECUTED, not only when it is proposed: B -> O is approved first, then S -> B is merged, then B -> O must fail
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'T', :'O', 'T into O (proposed first)', 'key-pm-04p-00001') AS opb \gset
SELECT core.set_actor(:'M2');
SELECT core.person_merge_approve(:'opb');
SELECT tt.merge(:'T', :'S', 'S into T (executed first)', :'M1', :'M2', :'M4') AS opa \gset
SELECT core.set_actor(:'M3');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'opb'), '23000', '%ambiguous merge chain%', 'PM-04p the second link of an overlapping chain is refused at execution');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'T') = 'ACTIVE' AND (SELECT status FROM core.person_merge_operations WHERE id = :'opb') = 'APPROVED' AND (SELECT count(*) FROM core.person_merges) = 1, 'PM-04q the refused chain link changed nothing: T is ACTIVE, its operation is still APPROVED, one merge record');
ROLLBACK;

-- ================================================================ PM-05 operation-level idempotency, duplicates
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'idempotent request', 'key-pm-05-op-0001') AS op1 \gset
SELECT core.person_merge_propose(:'S', :'T', 'idempotent request', 'key-pm-05-op-0001') AS op1b \gset
SELECT tt.assert(:'op1' = :'op1b' AND (SELECT count(*) FROM core.person_merge_operations) = 1, 'PM-05a the same key and the same request returns the same operation and writes one row');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.merge_proposed' AND details->>'operation_id' = :'op1') = 1, 'PM-05a2 a repeated proposal wrote one audit row');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'S', :'O'), '23000', 'PM-05b the same key with a different target is refused');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'O', :'T'), '23000', 'PM-05c the same key with a different source is refused');
SELECT core.set_actor(:'M2');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'S', :'T'), '23000', 'PM-05d the same key used by a different proposer is refused');
SELECT core.set_actor(:'M1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'a second request for S', 'key-pm-05-op-0002')$q$, :'S', :'O'), '23505', 'PM-05e a second OPEN operation for the same source under another key is a unique violation');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'a second request for S', 'key-pm-05-op-0003')$q$, :'S', :'T'), '23505', '%person_merge_ops_open_source_uq%', 'PM-05f the duplicate is refused by the named index even for the same pair');
SELECT core.set_actor(:'M2');
SELECT tt.assert(core.person_merge_approve(:'op1') = 'APPROVED' AND core.person_merge_approve(:'op1') = 'APPROVED', 'PM-05g approving twice by the same approver is a no-op that returns APPROVED');
SELECT core.set_actor(:'M3');
SELECT tt.assert(core.person_merge_execute(:'op1') = 'EXECUTED', 'PM-05h first execution');
SELECT count(*) AS n_merges FROM core.person_merges \gset
SELECT count(*) AS n_ledger FROM core.person_merge_relationships \gset
SELECT count(*) AS n_audit FROM core.audit_log WHERE action = 'person.merged' \gset
SELECT tt.assert(core.person_merge_execute(:'op1') = 'ALREADY_EXECUTED', 'PM-05i executing the same operation again returns ALREADY_EXECUTED');
SELECT tt.assert((SELECT count(*) FROM core.person_merges) = :n_merges AND (SELECT count(*) FROM core.person_merge_relationships) = :n_ledger AND (SELECT count(*) FROM core.audit_log WHERE action = 'person.merged') = :n_audit, 'PM-05j the duplicate execution added no merge record, no ledger row and no audit row');
SELECT core.set_actor(:'M1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'S is already merged', 'key-pm-05-op-0004')$q$, :'S', :'O'), '23000', 'PM-05k a new request for a person that is already merged is refused (one live merge per person)');
SELECT core.person_merge_propose(:'O', :'T', 'cancel me', 'key-pm-05-op-0005') AS opc \gset
SELECT tt.assert(core.person_merge_cancel(:'opc', 'no longer needed') = 'INVALIDATED' AND core.person_merge_cancel(:'opc', 'no longer needed') = 'ALREADY_INVALIDATED', 'PM-05l cancelling twice is a no-op the second time');
SELECT tt.expect_message(format($q$SELECT core.person_merge_cancel(%L, 'too late')$q$, :'op1'), '23000', '%only an open operation can be cancelled%', 'PM-05m an EXECUTED operation cannot be cancelled (it is reversed, not cancelled)');
SELECT core.person_merge_propose(:'O', :'T', 'after the cancelled one', 'key-pm-05-op-0006') AS opd \gset
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'opd') = 'PROPOSED', 'PM-05n after a cancellation a new proposal for the same source is accepted');
ROLLBACK;

-- ================================================================ PM-06 relationship transfer: only REPOINTABLE rows move; financial, clinical, historical and consent stay with the original person
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT count(*) AS n_consent FROM core.consent_records \gset
SELECT tt.assert(core.has_consent(:'S', 'marketing_messages') AND core.has_consent(:'S', 'clinical_data_sharing') AND NOT core.has_consent(:'S', 'photo_use') AND NOT core.has_consent(:'T', 'marketing_messages'), 'PM-06a precondition: S consented to marketing and clinical sharing and withdrew photo use; T has no consent');
SELECT tt.merge(:'T', :'S', 'relationship transfer', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 2 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'S') = 0 AND (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'T' AND id = :'ZB1') = 1, 'PM-06b the REPOINTABLE rows of the merged person (two in one table, one in another) now belong to the survivor');
SELECT tt.assert((SELECT person_id FROM core.zz_activity WHERE id = :'ZA3') = :'O', 'PM-06c a REPOINTABLE row of an unrelated person was not touched');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op' AND restored_at IS NULL) = 3 AND (SELECT count(DISTINCT registry_id) FROM core.person_merge_relationships WHERE operation_id = :'op') = 2, 'PM-06d the ledger lists exactly the three moved rows, from the two registered REPOINTABLE relationships');
SELECT tt.assert((SELECT person_id FROM core.zz_invoice WHERE id = :'ZI1') = :'S', 'PM-06e the FINANCIAL_SPECIAL row still names the original person (not moved, not rewritten)');
SELECT tt.assert((SELECT person_id FROM core.zz_clinical WHERE id = :'ZC1') = :'S' AND (SELECT count(*) FROM core.zz_clinical WHERE person_id = :'T') = 0, 'PM-06f the CLINICAL_SENSITIVE row still names the original person and the survivor gained no clinical row (clinical isolation)');
SELECT tt.assert((SELECT person_id FROM core.zz_history WHERE id = :'ZH1') = :'S', 'PM-06g the IMMUTABLE_HISTORICAL row still names the original person');
SELECT tt.assert((SELECT count(*) FROM core.consent_records) = :n_consent AND (SELECT count(*) FROM core.consent_records WHERE person_id = :'S') = 3 AND (SELECT count(*) FROM core.consent_records WHERE person_id = :'T') = 0, 'PM-06h consent: every record stays owned by the original person; none was moved, copied or created by the merge');
SELECT tt.assert(NOT core.has_consent(:'T', 'marketing_messages') AND NOT core.has_consent(:'T', 'clinical_data_sharing') AND NOT core.has_consent(:'S', 'marketing_messages'), 'PM-06i consent is not inferred: the survivor has none of the merged person''s consents, and the merged person answers false');
SELECT tt.assert((SELECT count(DISTINCT purpose) FROM core.consent_records WHERE person_id = :'S') = 3, 'PM-06j marketing, clinical and photo consent stay three distinct purposes on their own records');
SELECT tt.assert((SELECT (details->>'relationships_moved')::int FROM core.audit_log WHERE action = 'person.merged' AND details->>'operation_id' = :'op') = 3, 'PM-06k the audit row records how many relationships were moved');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT count(*) FROM core.persons WHERE id IN (:'S', :'T')) = 2, 'PM-06l the merged person row still exists (original identity and historical references are preserved)');
-- a ledger row can never name a non-REPOINTABLE relationship, even when written directly by an actor who may execute
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'O', :'T', 'ledger guard', 'key-pm-06-op-0001') AS op2 \gset
SELECT core.set_actor(:'M2');
SELECT core.person_merge_approve(:'op2');
SELECT core.set_actor(:'M3');
SELECT id AS reg_clin FROM core.person_relationship_registry WHERE ref_table = 'zz_clinical' \gset
SELECT id AS reg_inv FROM core.person_relationship_registry WHERE ref_table = 'zz_invoice' \gset
SELECT id AS reg_act FROM core.person_relationship_registry WHERE ref_table = 'zz_activity' \gset
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_clin', :'ZC1'), '23000', '%only a REPOINTABLE relationship%', 'PM-06m a clinical relationship cannot be written into the transfer ledger');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_inv', :'ZI1'), '23000', '%only a REPOINTABLE relationship%', 'PM-06n a financial relationship cannot be written into the transfer ledger');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA1'), '23000', '%does not belong to the source person%', 'PM-06o a ledger row must name a row that really belongs to the source person (ZA1 now belongs to the survivor)');
INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (:'A', :'op2', :'reg_act', :'ZA3');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op2') = 1, 'PM-06q control: the executor can record a row that really belongs to the source person of an APPROVED operation');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA3'), '23505', '%person_merge_relationships_tenant_id_operation_id_registry__key%', 'PM-06r a row can be recorded once per operation (unique ledger key)');
SELECT core.set_actor(:'M1');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA3'), '23000', '%executor must differ from the proposer and the approver%', 'PM-06p the proposer cannot write ledger rows');
ROLLBACK;

-- ================================================================ PM-07 atomicity: a failure after a partial transfer rolls the whole execution back, and a retry succeeds
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario();
UPDATE core.zz_activity2 SET note = 'poison' WHERE id = :'ZB1';
SET LOCAL ROLE app_runtime;
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'atomic transfer', 'key-pm-07-op-0001') AS op \gset
SELECT core.set_actor(:'M2');
SELECT core.person_merge_approve(:'op');
SELECT core.set_actor(:'M3');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), 'XX001', 'PM-07a the execution fails while the second table is being transferred (the first table was already moved inside the call)');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'S') = 2 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 0, 'PM-07b the rows moved in the first table were rolled back with the failed call');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT merged_into FROM core.persons WHERE id = :'S') IS NULL AND (SELECT count(*) FROM core.person_merges) = 0 AND (SELECT count(*) FROM core.person_merge_relationships) = 0 AND (SELECT count(*) FROM core.audit_log WHERE action = 'person.merged') = 0, 'PM-07c no merge record, no ledger row, no audit row, the person is still ACTIVE');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'APPROVED' AND (SELECT executed_by FROM core.person_merge_operations WHERE id = :'op') IS NULL, 'PM-07d the operation is still APPROVED and not executed');
RESET ROLE;
UPDATE core.zz_activity2 SET note = 'fixed' WHERE id = :'ZB1';
SET LOCAL ROLE app_runtime;
SELECT tt.assert(core.person_merge_execute(:'op') = 'EXECUTED', 'PM-07e after the cause is fixed the same operation executes');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 2 AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op') = 3, 'PM-07f the retry moved everything exactly once (three ledger rows)');
ROLLBACK;
-- a concurrent change of a REPOINTABLE row between approval and execution does not break the transfer: the rows are locked by key and counted
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'count check', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships g WHERE g.operation_id = :'op') = (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') + (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'T'), 'PM-07g the ledger count equals the number of rows now held by the survivor');
ROLLBACK;

-- ================================================================ PM-08 unmerge: restores only when it is safe; otherwise rejects and keeps the evidence
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT count(*) AS n_consent FROM core.consent_records \gset
SELECT tt.merge(:'T', :'S', 'merge then unmerge', :'M1', :'M2', :'M3') AS op \gset
SELECT core.set_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge(%L, 'unmerge without permission')$q$, :'op'), '42501', 'PM-08a a user without person.merge cannot unmerge');
SELECT core.set_actor(:'MB');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge(%L, 'unmerge with branch scope only')$q$, :'op'), '42501', 'PM-08b a branch-scoped holder cannot unmerge (whole tenant needed)');
SELECT core.set_actor(:'M4');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge(%L, 'x')$q$, :'op'), '23000', '%reason of at least three characters%', 'PM-08c an unmerge needs a reason');
SELECT tt.assert(core.person_unmerge(:'op', 'the two people were not the same person') = 'REVERSED', 'PM-08d a safe unmerge returns REVERSED');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT merged_into FROM core.persons WHERE id = :'S') IS NULL AND (SELECT status FROM core.persons WHERE id = :'T') = 'ACTIVE', 'PM-08e the merged person is ACTIVE again with its own identity; the survivor is unchanged');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'S') = 2 AND (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'S') = 1 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 0, 'PM-08f every moved row went back to the original person');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op' AND restored_at IS NULL) = 0 AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op') = 3, 'PM-08g the ledger is kept and every row is marked restored');
SELECT tt.assert((SELECT person_id FROM core.zz_invoice WHERE id = :'ZI1') = :'S' AND (SELECT person_id FROM core.zz_clinical WHERE id = :'ZC1') = :'S' AND (SELECT person_id FROM core.zz_history WHERE id = :'ZH1') = :'S', 'PM-08h financial, clinical and historical rows were never rewritten by the merge or by the unmerge');
SELECT tt.assert((SELECT count(*) FROM core.consent_records) = :n_consent AND (SELECT count(*) FROM core.consent_records WHERE person_id = :'S') = 3 AND core.has_consent(:'S', 'marketing_messages') AND NOT core.has_consent(:'T', 'marketing_messages'), 'PM-08i consent ownership after the unmerge is exactly as before the merge; merge and unmerge created no consent record');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'REVERSED' AND (SELECT reversed_by FROM core.person_merge_operations WHERE id = :'op') = :'M4' AND (SELECT count(*) FROM core.person_merges WHERE merged_id = :'S') = 1, 'PM-08j the operation is REVERSED by M4 and the append-only merge record is kept as evidence');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerged' AND details->>'operation_id' = :'op' AND actor_id = :'M4') = 1, 'PM-08k the unmerge is audited');
SELECT tt.assert(core.person_unmerge(:'op', 'second call') = 'ALREADY_REVERSED', 'PM-08l unmerging twice returns ALREADY_REVERSED and changes nothing');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%only an APPROVED operation can be executed%', 'PM-08m a REVERSED operation cannot be executed again');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_relationships SET restored_at = NULL WHERE operation_id = %L$q$, :'op'), '23000', 'PM-08n a restored ledger row cannot be reopened (restored_at is set once)');
-- the same pair can be merged again by a new operation after an unmerge
SELECT tt.merge(:'T', :'S', 'merge again after unmerge', :'M1', :'M2', :'M3') AS op2 \gset
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT count(*) FROM core.person_merges WHERE merged_id = :'S') = 2 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 2, 'PM-08o after an unmerge the same persons can be merged again by a new operation (two merge records, evidence of both)');
ROLLBACK;
-- unmerge of an operation that was never executed
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT core.set_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'never executed', 'key-pm-08-op-0001') AS op \gset
SELECT tt.expect_message(format($q$SELECT core.person_unmerge(%L, 'not executed')$q$, :'op'), '23000', '%only an EXECUTED operation can be reversed%', 'PM-08p only an EXECUTED operation can be reversed');
ROLLBACK;
-- ambiguous state: a moved row was repointed after the merge -> reject, preserve evidence, change nothing
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'will become ambiguous', :'M1', :'M2', :'M3') AS op \gset
UPDATE core.zz_activity SET person_id = :'U' WHERE id = :'ZA1';
SELECT core.set_actor(:'M4');
SELECT tt.assert(core.person_unmerge(:'op', 'try to unmerge an ambiguous state') = 'REJECTED', 'PM-08q an unmerge whose moved row was repointed afterwards is REJECTED');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'EXECUTED', 'PM-08r the rejection changed no person and the operation stays EXECUTED');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 1 AND (SELECT person_id FROM core.zz_activity WHERE id = :'ZA1') = :'U' AND (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'T') = 1, 'PM-08s nothing was restored: the other moved rows stay with the survivor and the repointed row stays where the later change put it');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op' AND restored_at IS NOT NULL) = 0, 'PM-08t no ledger row was marked restored');
SELECT tt.assert((SELECT reversal_blocked_reason FROM core.person_merge_operations WHERE id = :'op') LIKE '%was repointed after the merge%' AND (SELECT reversal_blocked_at FROM core.person_merge_operations WHERE id = :'op') IS NOT NULL, 'PM-08u the blocker is stored on the operation as evidence');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerge_rejected' AND details->>'operation_id' = :'op' AND actor_id = :'M4') = 1, 'PM-08v the rejection is audited with the blockers');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerged') = 0, 'PM-08w no unmerge was recorded');
ROLLBACK;
-- ambiguous state: the phone of the merged person is now held by another ACTIVE person
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'phone will be taken', :'M1', :'M2', :'M3') AS op \gset
INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (:'A', 'New holder', '+249933333333');
SELECT core.set_actor(:'M4');
SELECT core.person_unmerge(:'op', 'phone collision') AS res \gset
SELECT tt.assert(:'res' = 'REJECTED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT reversal_blocked_reason FROM core.person_merge_operations WHERE id = :'op') LIKE '%phone number%', 'PM-08x an unmerge that would give two ACTIVE persons the same phone is REJECTED and keeps the merge');
ROLLBACK;
-- the corrective workflow for a rejected unmerge is NOT implemented: nothing can edit the evidence or force the state
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'no forced reversal', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = %L$q$, :'S'), '23000', 'PM-08y a person cannot be forced back to ACTIVE while its operation is EXECUTED');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'forced' WHERE id = %L$q$, :'M4', :'op'), '42501', 'PM-08z the runtime cannot set REVERSED without the function (no session actor with the right, no privilege on the column path used by the guard)');
ROLLBACK;

-- ================================================================ PM-09 privileges, RLS and immutability of the new tables and functions
SELECT tt.assert(NOT has_table_privilege('public', 'core.person_merge_operations', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_merge_operations', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_merge_relationships', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.person_merge_operations', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.person_merge_relationships', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.person_merge_operations', 'TRUNCATE'), 'PM-09a nothing to PUBLIC or platform_admin; the runtime cannot delete or truncate operations or the ledger');
SELECT tt.assert(NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'source_person_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'target_person_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'reason', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'proposed_by', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'idempotency_key', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_operations', 'tenant_id', 'UPDATE'), 'PM-09b the runtime cannot update source, target, reason, proposer, key or tenant of an operation');
SELECT tt.assert(NOT has_column_privilege('app_runtime', 'core.person_merge_relationships', 'row_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_relationships', 'registry_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_merge_relationships', 'operation_id', 'UPDATE') AND has_column_privilege('app_runtime', 'core.person_merge_relationships', 'restored_at', 'UPDATE'), 'PM-09c the runtime can only set restored_at on a ledger row');
SELECT tt.assert((SELECT bool_and(relrowsecurity AND relforcerowsecurity) FROM pg_class WHERE oid IN ('core.person_merge_operations'::regclass, 'core.person_merge_relationships'::regclass)) AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('person_merge_operations','person_merge_relationships') AND policyname = 'tenant_isolation') = 2 AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('person_merge_operations','person_merge_relationships')) = 2, 'PM-09d RLS is enabled and forced on both tables with the tenant_isolation policy only');
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.person_merge_operations$q$, '42501', 'PM-09e the platform operator cannot read merge operations');
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.person_merge_relationships$q$, '42501', 'PM-09f the platform operator cannot read the transfer ledger');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.assert(core.current_actor_id() IS NULL, 'PM-09g control: current_actor_id answers NULL when no actor was set (it only reads the session setting)');
SELECT tt.expect_sqlstate($q$SELECT core.person_merge_propose('00000000-0000-7000-8000-0000000c1001', '00000000-0000-7000-8000-0000000c1002', 'no tenant', 'key-pm-09-op-0001')$q$, '42501', 'PM-09h with no tenant context a proposal raises');
SELECT tt.expect_sqlstate($q$SELECT core.set_actor(NULL)$q$, '22023', 'PM-09i the session actor cannot be set to NULL');
ROLLBACK;
SELECT tt.assert((SELECT bool_and(has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE') AND NOT has_function_privilege('platform_admin', f, 'EXECUTE')) FROM unnest(ARRAY['core.person_merge_propose(uuid,uuid,text,text)', 'core.person_merge_approve(uuid)', 'core.person_merge_cancel(uuid,text)', 'core.person_merge_execute(uuid)', 'core.person_unmerge(uuid,text)', 'core.set_actor(uuid)', 'core.current_actor_id()', 'core.require_person_merge_actor(uuid)', 'core.person_merge_fingerprint(uuid,uuid,uuid)']) f), 'PM-09j the workflow functions are executable by the runtime only (not PUBLIC, not platform_admin)');
SELECT tt.assert((SELECT bool_and(NOT has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE')) FROM unnest(ARRAY['core.person_merge_operations_guard()', 'core.person_merge_relationships_guard()', 'core.person_registry_guard()']) f), 'PM-09k the new guard functions cannot be called directly by the runtime or PUBLIC');
SELECT tt.assert((SELECT bool_and(NOT p.prosecdef) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'core' WHERE p.proname LIKE 'person\_%' OR p.proname IN ('set_actor', 'current_actor_id', 'require_person_merge_actor', 'unregistered_person_references', 'stale_person_registry_entries')), 'PM-09l none of the new functions is SECURITY DEFINER: every statement runs with the caller''s rights, RLS and guards');
SELECT tt.assert(position('pg_constraint' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) = 0 AND position('information_schema' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) = 0 AND position('person_relationship_registry' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) > 0 AND position('REPOINTABLE' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) > 0, 'PM-09m the merge reads its relationships from the registry (REPOINTABLE only) and never discovers foreign keys to update them blindly');

-- ================================================================ PM-10 the relationship registry and its schema guard
SELECT tt.assert((SELECT count(*) FROM core.person_relationship_registry WHERE classification = 'REPOINTABLE') = 0 AND (SELECT count(*) FROM core.person_relationship_registry) = 6, 'PM-10a today every relationship to a person is IMMUTABLE_HISTORICAL (six rows, none repointable): no domain table exists yet');
SELECT tt.assert((SELECT count(*) FROM core.unregistered_person_references()) = 0, 'PM-10b SCHEMA GUARD: every foreign key to core.persons has a registry classification (an unclassified new FK would fail here)');
SELECT tt.assert((SELECT count(*) FROM core.stale_person_registry_entries()) = 0, 'PM-10c SCHEMA GUARD: no registry row points at a foreign key that no longer exists');
BEGIN; SELECT tt.person_fixture_tables();
SELECT tt.assert((SELECT count(*) FROM core.unregistered_person_references()) = 0, 'PM-10d control: with the five stand-in tables all classified the guard stays empty');
CREATE TABLE core.zz_unclassified (id uuid PRIMARY KEY DEFAULT core.uuid_v7(), tenant_id uuid NOT NULL REFERENCES core.tenants(id), owner_person_id uuid NOT NULL, FOREIGN KEY (tenant_id, owner_person_id) REFERENCES core.persons (tenant_id, id));
SELECT tt.assert((SELECT count(*) FROM core.unregistered_person_references()) = 1 AND (SELECT ref_table FROM core.unregistered_person_references()) = 'zz_unclassified' AND (SELECT ref_column FROM core.unregistered_person_references()) = 'owner_person_id', 'PM-10e SCHEMA GUARD: a new foreign key to core.persons with no classification is detected (table and column named)');
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'zz_unclassified', 'owner_person_id', 'CLINICAL_SENSITIVE', 'Classified now: clinical, never moved by a merge.');
SELECT tt.assert((SELECT count(*) FROM core.unregistered_person_references()) = 0, 'PM-10f classifying the relationship clears the guard');
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'zz_activity', 'note', 'IMMUTABLE_HISTORICAL', 'A row that names a column which is not a foreign key to persons.');
SELECT tt.assert((SELECT count(*) FROM core.stale_person_registry_entries()) = 1 AND (SELECT ref_column FROM core.stale_person_registry_entries()) = 'note', 'PM-10g SCHEMA GUARD: a registry row that no longer matches a foreign key is reported as stale');
ROLLBACK;
BEGIN;
SELECT tt.expect_constraint($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons', 'merged_into2', 'SOMETIMES', 'a valid handling text')$q$, 'person_registry_classification_check', 'PM-10h an unknown classification is refused');
SELECT tt.expect_constraint($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons', 'merged_into2', 'IMMUTABLE_HISTORICAL', 'short')$q$, 'person_registry_handling_check', 'PM-10i a classification needs a handling note of at least ten characters');
SELECT tt.expect_constraint($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons; drop', 'x', 'IMMUTABLE_HISTORICAL', 'a valid handling text')$q$, 'person_registry_identifier_check', 'PM-10j identifiers must be plain lower-case names (the merge builds SQL from them)');
SELECT tt.expect_message($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'no_such_table', 'person_id', 'REPOINTABLE', 'a valid handling text')$q$, '23000', '%a REPOINTABLE relationship needs the table%', 'PM-10k a REPOINTABLE entry must name a real table with tenant_id, the person column and the key column');
SELECT tt.expect_sqlstate($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons', 'merged_into', 'REPOINTABLE', 'a valid handling text')$q$, '23505', 'PM-10l a relationship can be classified once (unique per table and column)');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons', 'x', 'IMMUTABLE_HISTORICAL', 'a valid handling text')$q$, '42501', 'PM-10m the runtime cannot write the registry');
SELECT tt.expect_sqlstate($q$UPDATE core.person_relationship_registry SET classification = 'REPOINTABLE'$q$, '42501', 'PM-10n the runtime cannot reclassify a relationship');
SELECT tt.assert((SELECT count(*) FROM core.person_relationship_registry) = 6, 'PM-10o the runtime can read the registry');
ROLLBACK;
SELECT tt.assert(NOT has_table_privilege('public', 'core.person_relationship_registry', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'UPDATE') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'DELETE') AND has_table_privilege('app_runtime', 'core.person_relationship_registry', 'SELECT') AND has_table_privilege('platform_admin', 'core.person_relationship_registry', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_relationship_registry', 'INSERT'), 'PM-10p registry privileges: read-only for the runtime and the platform operator, nothing to PUBLIC');
