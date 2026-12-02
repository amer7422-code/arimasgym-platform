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

-- Unmerge: propose (proposer) -> approve (approver); returns the unmerge operation id and leaves the session actor on the approver.
CREATE OR REPLACE FUNCTION tt.unmerge_prepare(p_merge_op uuid, p_reason text, p_proposer uuid, p_approver uuid) RETURNS uuid
LANGUAGE plpgsql AS $fn$
DECLARE v_u uuid;
BEGIN
  PERFORM tt.as_actor(p_proposer);
  v_u := core.person_unmerge_propose(p_merge_op, p_reason, 'tt-u-' || gen_random_uuid()::text);
  PERFORM tt.as_actor(p_approver);
  PERFORM core.person_unmerge_approve(v_u);
  RETURN v_u;
END $fn$;
-- The whole unmerge with three actors; returns the result text of the execution (REVERSED, REJECTED or INVALIDATED); leaves the actor on the executor.
CREATE OR REPLACE FUNCTION tt.unmerge(p_merge_op uuid, p_reason text, p_proposer uuid, p_approver uuid, p_executor uuid) RETURNS text
LANGUAGE plpgsql AS $fn$
DECLARE v_u uuid;
BEGIN
  v_u := tt.unmerge_prepare(p_merge_op, p_reason, p_proposer, p_approver);
  PERFORM tt.as_actor(p_executor);
  RETURN core.person_unmerge_execute(v_u);
END $fn$;
GRANT EXECUTE ON FUNCTION tt.unmerge_prepare(uuid, text, uuid, uuid), tt.unmerge(uuid, text, uuid, uuid, uuid) TO PUBLIC;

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
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'sod tests: S into T', 'key-pm-02-op-0001') AS op \gset
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '23000', '%approver must differ from the proposer%', 'PM-02a the proposer cannot approve their own proposal');
SELECT tt.as_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '42501', 'PM-02b an ACTIVE staff user without person.merge cannot approve');
SELECT tt.as_actor(:'M2');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%only an APPROVED operation can be executed%', 'PM-02c an operation that is not approved cannot be executed');
SELECT core.person_merge_approve(:'op');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%executor must differ from the proposer and the approver%', 'PM-02d the approver cannot execute');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%executor must differ from the proposer and the approver%', 'PM-02e the proposer cannot execute');
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '23000', '%only a PROPOSED operation can be approved%', 'PM-02e2 an approved operation cannot be approved again by someone else (no second approval path)');
SELECT tt.as_actor(:'MB');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '42501', 'PM-02f an executor holding person.merge for one branch only cannot execute (whole tenant needed)');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'APPROVED' AND (SELECT count(*) FROM core.person_merges) = 0, 'PM-02g every refused step left both persons ACTIVE, the operation APPROVED and no merge record');
-- the actor is the session actor: a column naming someone else is refused, with or without the permission
SELECT tt.as_actor(:'M3');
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
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'change after approval (target)', 'key-pm-03-op-0001') AS op1 \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op1');
UPDATE core.persons SET display_name = 'Target renamed' WHERE id = :'T';
SELECT tt.as_actor(:'M3');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (%L, %L, %L, %L, 'direct record after a change')$q$, :'A', :'T', :'S', :'M3'), '23000', '%changed after the approval%', 'PM-03a a merge record cannot be written for an approval that predates a change of the target');
SELECT tt.assert(core.person_merge_execute(:'op1') = 'INVALIDATED', 'PM-03b executing an approval that predates a change of the target returns INVALIDATED');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op1') = 'INVALIDATED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT count(*) FROM core.person_merges) = 0 AND (SELECT count(*) FROM core.person_merge_relationships) = 0, 'PM-03c nothing was merged, nothing was moved, and the operation is INVALIDATED');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.merge_invalidated' AND details->>'operation_id' = :'op1') = 1, 'PM-03d the invalidation is audited');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op1'), '23000', '%only an APPROVED operation can be executed%', 'PM-03e an INVALIDATED operation can never be executed (final)');
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op1'), '23000', '%only a PROPOSED operation can be approved%', 'PM-03f an INVALIDATED operation can never be approved again');
-- the same change on the SOURCE
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'change after approval (source)', 'key-pm-03-op-0002') AS op2 \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op2');
UPDATE core.persons SET email = 'changed@example.test' WHERE id = :'S';
SELECT tt.as_actor(:'M3');
SELECT tt.assert(core.person_merge_execute(:'op2') = 'INVALIDATED', 'PM-03g a change of the SOURCE person after the approval invalidates it too');
-- a fresh proposal and approval over the changed persons works
SELECT tt.merge(:'T', :'S', 'merge after re-approval', :'M1', :'M2', :'M3') AS op3 \gset
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op3') = 'EXECUTED', 'PM-03h a new proposal approved after the change executes normally');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
-- the approval also stops when the operation is changed: source, target, reason and proposer are immutable
SELECT tt.as_actor(:'M1');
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
SELECT tt.as_actor(:'M1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04a-00001')$q$, :'S', :'QB1'), '23000', 'PM-04a tenant A cannot merge its person into a person of tenant B (the other person is not visible and not valid)');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04b-00001')$q$, :'QB1', :'T'), '23000', 'PM-04b tenant A cannot merge a person of tenant B into its own person');
SELECT tt.as_actor(:'UB1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cross tenant', 'key-pm-04c-00001')$q$, :'S', :'T'), '42501', 'PM-04c a tenant B merge clerk acting in tenant A''s context holds no permission there');
SELECT core.set_tenant(:'B');
-- F-5: an assertion is bound to its tenant, so switching the tenant context ends it; the issuer signs a new one for tenant B
SELECT tt.assert(core.current_actor_id() IS NULL, 'PM-04c2 the assertion made for tenant A does not survive a switch of the tenant context to B');
SELECT tt.as_actor(:'UB1');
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
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'T into O after S into T', 'key-pm-04j-00001')$q$, :'T', :'O'), '23000', '%ambiguous merge chain%', 'PM-04j a person that others were merged into cannot itself be merged away (no chains)');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'cycle T into S', 'key-pm-04k-00001')$q$, :'T', :'S'), '23000', 'PM-04k a cycle (T into S after S into T) is refused');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'into a merged person', 'key-pm-04l-00001')$q$, :'O', :'S'), '23000', 'PM-04l nobody can be merged into a MERGED person');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'merged person again', 'key-pm-04m-00001')$q$, :'S', :'O'), '23000', 'PM-04m a MERGED person cannot be merged again (S into O after S into T)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET merged_into = %L WHERE id = %L$q$, :'S', :'T'), '23514', 'PM-04n the survivor cannot be pointed back at its merged person by a direct update (cycle)');
SELECT tt.assert((SELECT count(*) FROM core.persons WHERE status = 'MERGED') = 1 AND (SELECT count(*) FROM core.person_merges) = 1, 'PM-04o after all the refusals exactly one merge exists');
ROLLBACK;

BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
-- an overlapping chain is caught when it is EXECUTED, not only when it is proposed: B -> O is approved first, then S -> B is merged, then B -> O must fail
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'T', :'O', 'T into O (proposed first)', 'key-pm-04p-00001') AS opb \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'opb');
SELECT tt.merge(:'T', :'S', 'S into T (executed first)', :'M1', :'M2', :'M4') AS opa \gset
SELECT tt.as_actor(:'M3');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'opb'), '23000', '%ambiguous merge chain%', 'PM-04p the second link of an overlapping chain is refused at execution');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'T') = 'ACTIVE' AND (SELECT status FROM core.person_merge_operations WHERE id = :'opb') = 'APPROVED' AND (SELECT count(*) FROM core.person_merges) = 1, 'PM-04q the refused chain link changed nothing: T is ACTIVE, its operation is still APPROVED, one merge record');
ROLLBACK;

-- ================================================================ PM-05 operation-level idempotency, duplicates
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'idempotent request', 'key-pm-05-op-0001') AS op1 \gset
SELECT core.person_merge_propose(:'S', :'T', 'idempotent request', 'key-pm-05-op-0001') AS op1b \gset
SELECT tt.assert(:'op1' = :'op1b' AND (SELECT count(*) FROM core.person_merge_operations) = 1, 'PM-05a the same key and the same request returns the same operation and writes one row');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.merge_proposed' AND details->>'operation_id' = :'op1') = 1, 'PM-05a2 a repeated proposal wrote one audit row');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'S', :'O'), '23000', 'PM-05b the same key with a different target is refused');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'O', :'T'), '23000', 'PM-05c the same key with a different source is refused');
SELECT tt.as_actor(:'M2');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'idempotent request', 'key-pm-05-op-0001')$q$, :'S', :'T'), '23000', 'PM-05d the same key used by a different proposer is refused');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_merge_propose(%L, %L, 'a second request for S', 'key-pm-05-op-0002')$q$, :'S', :'O'), '23505', 'PM-05e a second OPEN operation for the same source under another key is a unique violation');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'a second request for S', 'key-pm-05-op-0003')$q$, :'S', :'T'), '23505', '%person_merge_ops_open_source_uq%', 'PM-05f the duplicate is refused by the named index even for the same pair');
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_merge_approve(:'op1') = 'APPROVED' AND core.person_merge_approve(:'op1') = 'APPROVED', 'PM-05g approving twice by the same approver is a no-op that returns APPROVED');
SELECT tt.as_actor(:'M3');
SELECT tt.assert(core.person_merge_execute(:'op1') = 'EXECUTED', 'PM-05h first execution');
SELECT count(*) AS n_merges FROM core.person_merges \gset
SELECT count(*) AS n_ledger FROM core.person_merge_relationships \gset
SELECT count(*) AS n_audit FROM core.audit_log WHERE action = 'person.merged' \gset
SELECT tt.assert(core.person_merge_execute(:'op1') = 'ALREADY_EXECUTED', 'PM-05i executing the same operation again returns ALREADY_EXECUTED');
SELECT tt.assert((SELECT count(*) FROM core.person_merges) = :n_merges AND (SELECT count(*) FROM core.person_merge_relationships) = :n_ledger AND (SELECT count(*) FROM core.audit_log WHERE action = 'person.merged') = :n_audit, 'PM-05j the duplicate execution added no merge record, no ledger row and no audit row');
SELECT tt.as_actor(:'M1');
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
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'O', :'T', 'ledger guard', 'key-pm-06-op-0001') AS op2 \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op2');
SELECT tt.as_actor(:'M3');
SELECT id AS reg_clin FROM core.person_relationship_registry WHERE ref_table = 'zz_clinical' \gset
SELECT id AS reg_inv FROM core.person_relationship_registry WHERE ref_table = 'zz_invoice' \gset
SELECT id AS reg_act FROM core.person_relationship_registry WHERE ref_table = 'zz_activity' \gset
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_clin', :'ZC1'), '23000', '%only a REPOINTABLE relationship%', 'PM-06m a clinical relationship cannot be written into the transfer ledger');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_inv', :'ZI1'), '23000', '%only a REPOINTABLE relationship%', 'PM-06n a financial relationship cannot be written into the transfer ledger');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA1'), '23000', '%does not belong to the source person%', 'PM-06o a ledger row must name a row that really belongs to the source person (ZA1 now belongs to the survivor)');
INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (:'A', :'op2', :'reg_act', :'ZA3');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op2') = 1, 'PM-06q control: the executor can record a row that really belongs to the source person of an APPROVED operation');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA3'), '23505', '%person_merge_relationships_tenant_id_operation_id_registry__key%', 'PM-06r a row can be recorded once per operation (unique ledger key)');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id) VALUES (%L, %L, %L, %L)$q$, :'A', :'op2', :'reg_act', :'ZA3'), '23000', '%executor must differ from the proposer and the approver%', 'PM-06p the proposer cannot write ledger rows');
ROLLBACK;

-- ================================================================ PM-07 atomicity: a failure after a partial transfer rolls the whole execution back, and a retry succeeds
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario();
UPDATE core.zz_activity2 SET note = 'poison' WHERE id = :'ZB1';
SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'atomic transfer', 'key-pm-07-op-0001') AS op \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op');
SELECT tt.as_actor(:'M3');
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

-- ================================================================ PM-08 unmerge (three people): restores only when it is safe; otherwise rejects and keeps the evidence
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT count(*) AS n_consent FROM core.consent_records \gset
SELECT tt.merge(:'T', :'S', 'merge then unmerge', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.as_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_propose(%L, 'unmerge without permission', 'key-pm-08a-00001')$q$, :'op'), '42501', 'PM-08a a user without person.merge cannot propose an unmerge');
SELECT tt.as_actor(:'MB');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_propose(%L, 'unmerge with branch scope only', 'key-pm-08b-00001')$q$, :'op'), '42501', 'PM-08b a branch-scoped holder cannot propose an unmerge (whole tenant needed)');
SELECT tt.as_actor(:'M4');
SELECT tt.expect_constraint(format($q$SELECT core.person_unmerge_propose(%L, 'x', 'key-pm-08c-00001')$q$, :'op'), 'person_unmerge_ops_reason_check', 'PM-08c an unmerge needs a reason of at least three characters');
SELECT tt.unmerge_prepare(:'op', 'the two people were not the same person', :'M4', :'M1') AS u \gset
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'REVERSED', 'PM-08d a safe unmerge by three different people returns REVERSED');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT merged_into FROM core.persons WHERE id = :'S') IS NULL AND (SELECT status FROM core.persons WHERE id = :'T') = 'ACTIVE', 'PM-08e the merged person is ACTIVE again with its own identity; the survivor is unchanged');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'S') = 2 AND (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'S') = 1 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 0, 'PM-08f every moved row went back to the original person');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op' AND restored_at IS NULL) = 0 AND (SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op') = 3, 'PM-08g the ledger is kept and every row is marked restored');
SELECT tt.assert((SELECT person_id FROM core.zz_invoice WHERE id = :'ZI1') = :'S' AND (SELECT person_id FROM core.zz_clinical WHERE id = :'ZC1') = :'S' AND (SELECT person_id FROM core.zz_history WHERE id = :'ZH1') = :'S', 'PM-08h financial, clinical and historical rows were never rewritten by the merge or by the unmerge');
SELECT tt.assert((SELECT count(*) FROM core.consent_records) = :n_consent AND (SELECT count(*) FROM core.consent_records WHERE person_id = :'S') = 3 AND core.has_consent(:'S', 'marketing_messages') AND NOT core.has_consent(:'T', 'marketing_messages'), 'PM-08i consent ownership after the unmerge is exactly as before the merge; merge and unmerge created no consent record');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'REVERSED' AND (SELECT reversed_by FROM core.person_merge_operations WHERE id = :'op') = :'M2' AND (SELECT count(*) FROM core.person_merges WHERE merged_id = :'S') = 1 AND (SELECT status FROM core.person_unmerge_operations WHERE id = :'u') = 'EXECUTED', 'PM-08j the merge operation is REVERSED by the executor M2, its unmerge operation is EXECUTED, and the append-only merge record is kept as evidence');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerged' AND details->>'operation_id' = :'op' AND details->>'unmerge_operation_id' = :'u' AND actor_id = :'M2') = 1, 'PM-08k the unmerge is audited with both operation ids, the executor, and the proposer and approver');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'ALREADY_REVERSED', 'PM-08l executing the same unmerge twice returns ALREADY_REVERSED and changes nothing');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%only an APPROVED operation can be executed%', 'PM-08m a REVERSED merge operation cannot be executed again');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_relationships SET restored_at = NULL WHERE operation_id = %L$q$, :'op'), '23000', 'PM-08n a restored ledger row cannot be reopened (restored_at is set once)');
-- the same pair can be merged again by a new operation after an unmerge
SELECT tt.merge(:'T', :'S', 'merge again after unmerge', :'M1', :'M2', :'M3') AS op2 \gset
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT count(*) FROM core.person_merges WHERE merged_id = :'S') = 2 AND (SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 2, 'PM-08o after an unmerge the same persons can be merged again by a new operation (two merge records, evidence of both)');
ROLLBACK;
-- unmerge of an operation that was never executed
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'never executed', 'key-pm-08-op-0001') AS op \gset
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_propose(%L, 'not executed', 'key-pm-08p-00001')$q$, :'op'), '23000', '%needs an EXECUTED merge operation%', 'PM-08p only an EXECUTED merge operation can be unmerged');
ROLLBACK;
-- ambiguous state: a moved row was repointed after the merge -> reject, preserve evidence, change nothing
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'will become ambiguous', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'try to unmerge an ambiguous state', :'M4', :'M1') AS u \gset
UPDATE core.zz_activity SET person_id = :'U' WHERE id = :'ZA1';
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'REJECTED', 'PM-08q an unmerge whose moved row was repointed afterwards is REJECTED');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'EXECUTED', 'PM-08r the rejection changed no person and the merge operation stays EXECUTED');
SELECT tt.assert((SELECT count(*) FROM core.zz_activity WHERE person_id = :'T') = 1 AND (SELECT person_id FROM core.zz_activity WHERE id = :'ZA1') = :'U' AND (SELECT count(*) FROM core.zz_activity2 WHERE person_id = :'T') = 1, 'PM-08s nothing was restored: the other moved rows stay with the survivor and the repointed row stays where the later change put it');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_relationships WHERE operation_id = :'op' AND restored_at IS NOT NULL) = 0, 'PM-08t no ledger row was marked restored');
SELECT tt.assert((SELECT reversal_blocked_reason FROM core.person_merge_operations WHERE id = :'op') LIKE '%was repointed after the merge%' AND (SELECT reversal_blocked_at FROM core.person_merge_operations WHERE id = :'op') IS NOT NULL, 'PM-08u the blocker is stored on the merge operation as evidence');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerge_rejected' AND details->>'operation_id' = :'op' AND actor_id = :'M2') = 1, 'PM-08v the rejection is audited with the blockers');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerged') = 0, 'PM-08w no unmerge was recorded');
SELECT tt.assert((SELECT status FROM core.person_unmerge_operations WHERE id = :'u') = 'REJECTED' AND (SELECT rejected_by FROM core.person_unmerge_operations WHERE id = :'u') = :'M2' AND (SELECT rejection_reason FROM core.person_unmerge_operations WHERE id = :'u') LIKE '%repointed%', 'PM-08w2 the unmerge operation is REJECTED by the third person with the blockers as its reason');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'REJECTED', 'PM-08w3 executing a rejected unmerge again returns REJECTED and changes nothing (no retry loop, no forced reversal)');
SELECT tt.as_actor(:'M4');
SELECT core.person_unmerge_propose(:'op', 'second attempt after a rejection', 'key-pm-08w4-00001') AS u2 \gset
SELECT tt.assert((SELECT status FROM core.person_unmerge_operations WHERE id = :'u2') = 'PROPOSED', 'PM-08w4 a rejected unmerge frees the slot: a new proposal (and a new approval) is needed');
ROLLBACK;
-- ambiguous state: the phone of the merged person is now held by another ACTIVE person
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'phone will be taken', :'M1', :'M2', :'M3') AS op \gset
INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (:'A', 'New holder', '+249933333333');
SELECT tt.unmerge(:'op', 'phone collision', :'M4', :'M1', :'M2') AS res \gset
SELECT tt.assert(:'res' = 'REJECTED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT reversal_blocked_reason FROM core.person_merge_operations WHERE id = :'op') LIKE '%phone number%', 'PM-08x an unmerge that would give two ACTIVE persons the same phone is REJECTED and keeps the merge');
ROLLBACK;
-- the corrective workflow for a rejected unmerge is NOT implemented: nothing can edit the evidence or force the state
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'no forced reversal', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = %L$q$, :'S'), '23000', 'PM-08y a person cannot be forced back to ACTIVE while its operation is EXECUTED');
SELECT tt.as_actor(:'M4');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'forced' WHERE id = %L$q$, :'M5', :'op'), '42501', 'PM-08z naming someone other than the session actor in reversed_by is refused (42501)');
SELECT tt.expect_sqlstate($q$SELECT core.person_unmerge(gen_random_uuid(), 'old single-call unmerge')$q$, '42883', 'PM-08z2 the old single-call core.person_unmerge(uuid, text), which needed person.merge only, no longer exists');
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
SELECT tt.expect_sqlstate($q$SELECT core.set_actor('00000000-0000-7000-8000-00000000dead')$q$, '42883', 'PM-09i core.set_actor no longer exists: the unauthenticated claim was removed (F-5, migration 0017)');
ROLLBACK;
SELECT tt.assert((SELECT bool_and(has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE') AND NOT has_function_privilege('platform_admin', f, 'EXECUTE')) FROM unnest(ARRAY['core.person_merge_propose(uuid,uuid,text,text)', 'core.person_merge_approve(uuid)', 'core.person_merge_cancel(uuid,text)', 'core.person_merge_execute(uuid)', 'core.person_unmerge_propose(uuid,text,text)', 'core.person_unmerge_approve(uuid)', 'core.person_unmerge_cancel(uuid,text)', 'core.person_unmerge_execute(uuid)', 'core.person_unmerge_fingerprint(uuid,uuid)', 'core.assume_actor(text)', 'core.current_actor_id()', 'core.require_person_merge_actor(uuid)', 'core.person_merge_fingerprint(uuid,uuid,uuid)']) f), 'PM-09j the workflow functions are executable by the runtime only (not PUBLIC, not platform_admin)');
SELECT tt.assert((SELECT bool_and(NOT has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE')) FROM unnest(ARRAY['core.person_merge_operations_guard()', 'core.person_unmerge_operations_guard()', 'core.person_merge_reversal_consistency()', 'core.person_merge_relationships_guard()', 'core.person_registry_guard()']) f), 'PM-09k the new guard functions cannot be called directly by the runtime or PUBLIC');
SELECT tt.assert((SELECT bool_and(NOT p.prosecdef) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'core' WHERE (p.proname LIKE 'person\_%' AND p.proname <> 'person_operation_audit') OR p.proname IN ('require_person_merge_actor', 'unregistered_person_references', 'stale_person_registry_entries')), 'PM-09l none of the person workflow functions is SECURITY DEFINER: every statement runs with the caller''s rights, RLS and guards. The only definer functions are the F-5 identity and audit functions, pinned exactly by AA-14');
SELECT tt.assert(position('pg_constraint' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) = 0 AND position('information_schema' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) = 0 AND position('person_relationship_registry' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) > 0 AND position('REPOINTABLE' IN pg_get_functiondef('core.person_merge_execute(uuid)'::regprocedure)) > 0, 'PM-09m the merge reads its relationships from the registry (REPOINTABLE only) and never discovers foreign keys to update them blindly');

SELECT tt.assert(NOT has_table_privilege('public', 'core.person_unmerge_operations', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_unmerge_operations', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'TRUNCATE') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'REFERENCES') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'TRIGGER'), 'PM-09n unmerge operations: nothing to PUBLIC or platform_admin; the runtime cannot delete, truncate, reference or attach triggers');
SELECT tt.assert((SELECT bool_and(NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', c, 'UPDATE')) FROM unnest(ARRAY['id', 'tenant_id', 'merge_operation_id', 'source_person_id', 'target_person_id', 'reason', 'idempotency_key', 'proposed_by', 'proposed_at', 'created_at']) c) AND (SELECT bool_and(has_column_privilege('app_runtime', 'core.person_unmerge_operations', c, 'UPDATE')) FROM unnest(ARRAY['status', 'approved_by', 'approved_at', 'approval_fingerprint', 'executed_by', 'executed_at', 'rejected_by', 'rejected_at', 'rejection_reason', 'invalidated_reason']) c), 'PM-09o the runtime can update only the status and the workflow columns of an unmerge operation; the operation details (merge, source, target, reason, proposer, key) have no UPDATE privilege');
SELECT tt.assert((SELECT bool_and(relrowsecurity AND relforcerowsecurity) FROM pg_class WHERE oid = 'core.person_unmerge_operations'::regclass) AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename = 'person_unmerge_operations') = 1 AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename = 'person_unmerge_operations' AND policyname = 'tenant_isolation') = 1, 'PM-09p RLS is enabled and forced on person_unmerge_operations with the tenant_isolation policy only');
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.person_unmerge_operations$q$, '42501', 'PM-09q the platform operator cannot read unmerge operations');
ROLLBACK;
SELECT tt.assert((SELECT c.relowner = 'app_migrator'::regrole FROM pg_class c WHERE c.oid = 'core.person_unmerge_operations'::regclass) AND (SELECT bool_and(NOT p.prosecdef AND p.proowner = 'app_migrator'::regrole) FROM pg_proc p WHERE p.oid IN ('core.person_unmerge_propose(uuid,text,text)'::regprocedure, 'core.person_unmerge_approve(uuid)'::regprocedure, 'core.person_unmerge_cancel(uuid,text)'::regprocedure, 'core.person_unmerge_execute(uuid)'::regprocedure, 'core.person_unmerge_fingerprint(uuid,uuid)'::regprocedure)), 'PM-09r the unmerge table and functions are owned by the migration owner and none is SECURITY DEFINER');

-- ================================================================ PM-10 the relationship registry and its schema guard
-- CHANGED in 1C-5 (owner D-4): the registry now has nine rows: eight IMMUTABLE_HISTORICAL and one MERGE_BLOCKING (core.employees.person_id); none repointable
SELECT tt.assert((SELECT count(*) FROM core.person_relationship_registry WHERE classification = 'REPOINTABLE') = 0 AND (SELECT count(*) FROM core.person_relationship_registry WHERE classification = 'IMMUTABLE_HISTORICAL') = 8 AND (SELECT count(*) FROM core.person_relationship_registry WHERE classification = 'MERGE_BLOCKING') = 1 AND (SELECT count(*) FROM core.person_relationship_registry) = 9, 'PM-10a every relationship to a person is IMMUTABLE_HISTORICAL (eight rows) except core.employees.person_id which is MERGE_BLOCKING (D-4); none repointable');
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
-- CHANGED in 1C-5: eight rows became nine (the MERGE_BLOCKING row for core.employees.person_id)
SELECT tt.assert((SELECT count(*) FROM core.person_relationship_registry) = 9, 'PM-10o the runtime can read the registry');
ROLLBACK;
SELECT tt.assert(NOT has_table_privilege('public', 'core.person_relationship_registry', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'UPDATE') AND NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'DELETE') AND has_table_privilege('app_runtime', 'core.person_relationship_registry', 'SELECT') AND has_table_privilege('platform_admin', 'core.person_relationship_registry', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_relationship_registry', 'INSERT'), 'PM-10p registry privileges: read-only for the runtime and the platform operator, nothing to PUBLIC');

-- ================================================================ PM-11 unmerge separation of duties: proposer, approver and executor are three different people
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'unmerge sod tests', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.as_actor(:'M4');
SELECT core.person_unmerge_propose(:'op', 'unmerge sod tests', 'key-pm-11-op-0001') AS u \gset
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_approve(%L)$q$, :'u'), '23000', '%approver must differ from the proposer%', 'PM-11a the proposer cannot approve their own unmerge');
SELECT tt.as_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_approve(%L)$q$, :'u'), '42501', 'PM-11b an ACTIVE staff user without person.merge cannot approve an unmerge');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_execute(%L)$q$, :'u'), '23000', '%only an APPROVED unmerge operation can be executed%', 'PM-11c an unmerge that is not approved cannot be executed');
SELECT core.person_unmerge_approve(:'u');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_execute(%L)$q$, :'u'), '23000', '%executor must differ from the proposer and the approver%', 'PM-11d the approver cannot execute the unmerge');
SELECT tt.as_actor(:'M4');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_execute(%L)$q$, :'u'), '23000', '%executor must differ from the proposer and the approver%', 'PM-11e the proposer cannot execute the unmerge');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_approve(%L)$q$, :'u'), '23000', '%only a PROPOSED unmerge operation can be approved%', 'PM-11e2 an approved unmerge cannot be approved again by someone else (no second approval path)');
SELECT tt.as_actor(:'MB');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_execute(%L)$q$, :'u'), '42501', 'PM-11f an executor holding person.merge for one branch only cannot execute (whole tenant needed)');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'EXECUTED' AND (SELECT status FROM core.person_unmerge_operations WHERE id = :'u') = 'APPROVED' AND (SELECT count(*) FROM core.person_merge_relationships WHERE restored_at IS NOT NULL) = 0, 'PM-11g every refused step left the person MERGED, the merge EXECUTED, the unmerge APPROVED and nothing restored');
SELECT tt.as_actor(:'M3');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_unmerge_operations SET status = 'EXECUTED', executed_by = %L WHERE id = %L$q$, :'M2', :'u'), '42501', 'PM-11h an executor column naming someone other than the session actor is refused');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'REVERSED', 'PM-11i M4 proposed, M1 approved, M3 executed: three different people execute the exact approved unmerge');
SELECT tt.assert((SELECT proposed_by FROM core.person_unmerge_operations WHERE id = :'u') = :'M4' AND (SELECT approved_by FROM core.person_unmerge_operations WHERE id = :'u') = :'M1' AND (SELECT executed_by FROM core.person_unmerge_operations WHERE id = :'u') = :'M3' AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE', 'PM-11j the operation records proposer, approver and executor and the person is ACTIVE again');
ROLLBACK;
-- the CHECK constraints stand behind the triggers: each equality has its own named constraint (guard trigger off in this block, so the CHECK is what refuses)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'unmerge check constraints', :'M1', :'M2', :'M3') AS op \gset
RESET ROLE;
ALTER TABLE core.person_unmerge_operations DISABLE TRIGGER person_unmerge_operations_guard;
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11k-00001', 'APPROVED', %L, %L, 'f')$q$, :'A', :'op', :'S', :'T', :'M4', :'M4'), 'person_unmerge_ops_sod_proposer_approver_check', 'PM-11k CHECK: the unmerge approver cannot be the proposer');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11l-00001', 'EXECUTED', %L, %L, 'f', %L)$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'M1'), 'person_unmerge_ops_sod_approver_executor_check', 'PM-11l CHECK: the unmerge executor cannot be the approver');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11m-00001', 'EXECUTED', %L, %L, 'f', %L)$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'M4'), 'person_unmerge_ops_sod_proposer_executor_check', 'PM-11m CHECK: the unmerge executor cannot be the proposer');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, rejected_by, rejected_at, rejection_reason) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11n-00001', 'REJECTED', %L, %L, 'f', %L, now(), 'blocked here')$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'M4'), 'person_unmerge_ops_sod_rejector_check', 'PM-11n CHECK: whoever rejects at execution cannot be the proposer');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11o-00001', 'APPROVED', %L, %L)$q$, :'A', :'op', :'S', :'T', :'M4', :'M1'), 'person_unmerge_ops_state_check', 'PM-11o CHECK: an APPROVED unmerge carries its approval fingerprint');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11p-00001', %L)$q$, :'A', :'op', :'S', :'S', :'M4'), 'person_unmerge_ops_distinct_check', 'PM-11p CHECK: source and target of an unmerge are different persons');
SELECT tt.expect_error(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11q-00001', 'DONE', %L)$q$, :'A', :'op', :'S', :'T', :'M4'), 'PM-11q CHECK: an unknown status is refused');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, %L, 'x reason', 'short', %L)$q$, :'A', :'op', :'S', :'T', :'M4'), 'person_unmerge_ops_key_check', 'PM-11p2 CHECK: an idempotency key shorter than 8 characters is refused');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, %L, 'xx', 'key-pm-11p3-0001', %L)$q$, :'A', :'op', :'S', :'T', :'M4'), 'person_unmerge_ops_reason_check', 'PM-11p3 CHECK: a reason shorter than 3 characters is refused');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by, invalidated_reason) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11p4-0001', %L, 'stray invalidation')$q$, :'A', :'op', :'S', :'T', :'M4'), 'person_unmerge_ops_invalidated_check', 'PM-11p4 CHECK: an invalidation reason on a row that is not INVALIDATED is refused');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by, rejected_by, rejected_at, rejection_reason) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11p5-0001', %L, %L, now(), 'stray rejection')$q$, :'A', :'op', :'S', :'T', :'M4', :'M1'), 'person_unmerge_ops_rejected_check', 'PM-11p5 CHECK: rejection columns on a row that is not REJECTED are refused');
INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (:'A', :'op', :'S', :'T', 'x reason', 'key-pm-11r-00001', 'EXECUTED', :'M4', :'M1', 'f', :'M3');
SELECT tt.assert((SELECT count(*) FROM core.person_unmerge_operations) = 1, 'PM-11r control: three distinct identities satisfy every named constraint');
SELECT tt.expect_message(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-11s-00001', 'EXECUTED', %L, %L, 'f', %L)$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'M3'), '23505', '%person_unmerge_ops_live_merge_uq%', 'PM-11s the named partial index allows one EXECUTED unmerge per merge operation');
ROLLBACK;
-- no permission is granted automatically and the tenant ceiling still applies
SELECT tt.assert((SELECT count(*) FROM core.permissions WHERE code LIKE 'person.%') = 1 AND (SELECT sensitive FROM core.permissions WHERE code = 'person.merge') IS TRUE AND (SELECT count(*) FROM core.role_permissions WHERE permission_code = 'person.merge' AND role_id IN (SELECT id FROM core.roles WHERE kind = 'SYSTEM')) = 0, 'PM-11t unmerge introduces no new permission code: person.merge (SENSITIVE) is the only person permission and no SYSTEM role was granted it');
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'ceiling check', :'M1', :'M2', :'M3') AS op \gset
RESET ROLE;
DELETE FROM core.tenant_permissions WHERE tenant_id = :'A' AND permission_code = 'person.merge';
SET LOCAL ROLE app_runtime;
SELECT tt.assert(NOT core.has_permission(:'M4', 'person.merge') AND NOT core.has_permission(:'M1', 'person.merge'), 'PM-11u lowering the tenant ceiling removes person.merge from every role, custom roles included');
SELECT tt.as_actor(:'M4');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_propose(%L, 'ceiling lowered', 'key-pm-11u-00001')$q$, :'op'), '42501', 'PM-11v with person.merge outside the tenant ceiling nobody can propose an unmerge');
ROLLBACK;

-- ================================================================ PM-12 an approved unmerge is invalidated by any material change to what it was approved for
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'invalidation', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'invalidation (target changes)', :'M4', :'M1') AS u1 \gset
UPDATE core.persons SET display_name = 'Target renamed after approval' WHERE id = :'T';
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_unmerge_execute(:'u1') = 'INVALIDATED', 'PM-12a executing an approval that predates a change of the target person returns INVALIDATED');
SELECT tt.assert((SELECT status FROM core.person_unmerge_operations WHERE id = :'u1') = 'INVALIDATED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'MERGED' AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'EXECUTED' AND (SELECT count(*) FROM core.person_merge_relationships WHERE restored_at IS NOT NULL) = 0, 'PM-12b nothing was reversed, nothing was restored, and the unmerge is INVALIDATED');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.unmerge_invalidated' AND details->>'unmerge_operation_id' = :'u1') = 1, 'PM-12c the invalidation is audited');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_execute(%L)$q$, :'u1'), '23000', '%only an APPROVED unmerge operation can be executed%', 'PM-12d an INVALIDATED unmerge can never be executed (final)');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_approve(%L)$q$, :'u1'), '23000', '%only a PROPOSED unmerge operation can be approved%', 'PM-12e an INVALIDATED unmerge can never be approved again');
SELECT tt.assert(tt.unmerge(:'op', 'invalidation (fresh proposal)', :'M4', :'M1', :'M2') = 'REVERSED', 'PM-12f a new proposal approved after the change executes normally');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'invalidation by scope', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'invalidation (the set of rows to restore changes)', :'M4', :'M1') AS u \gset
RESET ROLE;
ALTER TABLE core.person_merge_relationships DISABLE TRIGGER USER;
DELETE FROM core.person_merge_relationships WHERE id = (SELECT id FROM core.person_merge_relationships WHERE operation_id = :'op' ORDER BY id LIMIT 1);
ALTER TABLE core.person_merge_relationships ENABLE TRIGGER USER;
SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_unmerge_execute(:'u') = 'INVALIDATED', 'PM-12g a change of the SCOPE (the ledger rows to restore) after the approval invalidates it');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'invalidation by operation details', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'operation details are fixed once proposed', :'M4', :'M1') AS u \gset
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_unmerge_operations SET reason = 'a different reason' WHERE id = %L$q$, :'u'), '42501', 'PM-12h the runtime has no privilege to change the reason of an unmerge operation');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_unmerge_operations SET target_person_id = %L WHERE id = %L$q$, :'U', :'u'), '42501', 'PM-12i the runtime has no privilege to change the target of an unmerge operation');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_unmerge_operations SET merge_operation_id = %L WHERE id = %L$q$, :'op', :'u'), '42501', 'PM-12j the runtime has no privilege to change the merge operation an unmerge refers to');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_unmerge_operations SET approval_fingerprint = 'forged' WHERE id = %L$q$, :'u'), '23000', 'PM-12k the stored approval fingerprint cannot be rewritten (the guard refuses every update of an APPROVED operation except its three exits)');
RESET ROLE;
SELECT tt.expect_message(format($q$UPDATE core.person_unmerge_operations SET reason = 'a different reason' WHERE id = %L$q$, :'u'), '23000', '%never change%', 'PM-12l even the table owner path is stopped: the details of an unmerge never change (trigger)');
SELECT tt.expect_error(format($q$DELETE FROM core.person_unmerge_operations WHERE id = %L$q$, :'u'), 'PM-12m an unmerge operation cannot be deleted (trigger), also for the table owner');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'duplicate unmerge', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.as_actor(:'M4');
SELECT core.person_unmerge_propose(:'op', 'first unmerge request', 'key-pm-12o-00001') AS ua \gset
SELECT core.person_unmerge_propose(:'op', 'first unmerge request', 'key-pm-12o-00001') AS ub \gset
SELECT tt.assert(:'ua' = :'ub' AND (SELECT count(*) FROM core.person_unmerge_operations) = 1, 'PM-12o the same key and the same request returns the same unmerge operation and writes one row');
SELECT tt.expect_sqlstate(format($q$SELECT core.person_unmerge_propose(%L, 'a different reason', 'key-pm-12o-00001')$q$, :'op'), '23000', 'PM-12p the same key with a different reason is refused');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_propose(%L, 'a second open unmerge', 'key-pm-12o-00002')$q$, :'op'), '23505', '%person_unmerge_ops_open_merge_uq%', 'PM-12q a second OPEN unmerge for the same merge is refused by the named index');
SELECT core.person_unmerge_cancel(:'ua', 'not needed') AS c1 \gset
SELECT core.person_unmerge_cancel(:'ua', 'not needed') AS c2 \gset
SELECT tt.assert(:'c1' = 'INVALIDATED' AND :'c2' = 'ALREADY_INVALIDATED', 'PM-12r cancelling an open unmerge twice is a no-op the second time');
SELECT core.person_unmerge_propose(:'op', 'a new request after the cancel', 'key-pm-12s-00001') AS ud \gset
SELECT tt.assert((SELECT status FROM core.person_unmerge_operations WHERE id = :'ud') = 'PROPOSED', 'PM-12s a cancelled (INVALIDATED) unmerge frees the slot: a new proposal is possible and needs its own approval');
ROLLBACK;

-- ================================================================ PM-13 the merge operation cannot be reversed around the three-person unmerge
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'bypass attempts', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.as_actor(:'M4');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'forced direct reversal' WHERE id = %L$q$, :'M4', :'op'), '23000', '%only under an APPROVED unmerge operation%', 'PM-13a a direct UPDATE to REVERSED with no unmerge operation at all is refused');
SELECT core.person_unmerge_propose(:'op', 'bypass unmerge', 'key-pm-13-op-0001') AS u \gset
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'bypass unmerge' WHERE id = %L$q$, :'M4', :'op'), '23000', '%only under an APPROVED unmerge operation%', 'PM-13b a PROPOSED (not approved) unmerge is not enough');
SELECT tt.as_actor(:'M1');
SELECT core.person_unmerge_approve(:'u');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'bypass unmerge' WHERE id = %L$q$, :'M1', :'op'), '23000', '%must differ from the proposer and the approver of the unmerge%', 'PM-13c the approver cannot reverse the merge directly');
SELECT tt.as_actor(:'M4');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'bypass unmerge' WHERE id = %L$q$, :'M4', :'op'), '23000', '%must differ from the proposer and the approver of the unmerge%', 'PM-13d the proposer cannot reverse the merge directly');
SELECT tt.as_actor(:'M5');
SELECT tt.expect_sqlstate(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'bypass unmerge' WHERE id = %L$q$, :'M5', :'op'), '42501', 'PM-13e a user without person.merge cannot reverse the merge directly');
SELECT tt.as_actor(:'M2');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'another reason' WHERE id = %L$q$, :'M2', :'op'), '23000', '%reason of the approved unmerge%', 'PM-13f the reversal reason must be the approved unmerge''s reason (the exact approved operation)');
-- a third holder writes the exact approved reason directly: the row guard accepts the three identities, the deferred consistency check does not accept a reversal that did nothing else
UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = :'M2', reversal_reason = 'bypass unmerge' WHERE id = :'op';
SELECT tt.expect_message($q$SET CONSTRAINTS core.person_merge_reversal_consistency IMMEDIATE$q$, '23000', '%needs its executed unmerge operation%', 'PM-13g a direct REVERSED update cannot be committed: the executed unmerge operation is missing (deferred check)');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'bypass after change', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'bypass after change', :'M4', :'M1') AS u \gset
UPDATE core.persons SET email = 'changed@example.test' WHERE id = :'T';
SELECT tt.as_actor(:'M2');
SELECT tt.expect_message(format($q$UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = %L, reversal_reason = 'bypass after change' WHERE id = %L$q$, :'M2', :'op'), '23000', '%changed after the unmerge was approved%', 'PM-13h a direct reversal is refused when a person changed after the unmerge was approved');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'half done reversal', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'half done reversal', :'M4', :'M1') AS u \gset
SELECT tt.as_actor(:'M2');
-- the third person reverses the merge row directly and reactivates the person but leaves the moved rows with the survivor: the commit is refused
UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = :'M2', reversal_reason = 'half done reversal' WHERE id = :'op';
UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = :'S';
UPDATE core.person_unmerge_operations SET status = 'EXECUTED', executed_by = :'M2' WHERE id = :'u';
SELECT tt.expect_message($q$SET CONSTRAINTS core.person_merge_reversal_consistency IMMEDIATE$q$, '23000', '%every moved row restored%', 'PM-13i even with the person ACTIVE and the unmerge EXECUTED, a reversal that left moved rows with the survivor cannot be committed');
ROLLBACK;

-- ================================================================ PM-14 the relationship registry cannot be changed by any runtime role: behavioural proof on real roles
CREATE OR REPLACE FUNCTION tt.registry_writes_denied(p_role text) RETURNS integer
LANGUAGE plpgsql AS $fn$
DECLARE s text; n integer := 0;
BEGIN
  FOREACH s IN ARRAY ARRAY[
    $q$INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES ('core', 'persons', 'x', 'IMMUTABLE_HISTORICAL', 'a valid handling text')$q$,
    $q$UPDATE core.person_relationship_registry SET classification = 'REPOINTABLE'$q$,
    $q$UPDATE core.person_relationship_registry SET handling = 'rewritten handling note'$q$,
    $q$DELETE FROM core.person_relationship_registry$q$,
    $q$TRUNCATE core.person_relationship_registry$q$] LOOP
    BEGIN
      EXECUTE format('SET LOCAL ROLE %I', p_role);
      EXECUTE s;
      RESET ROLE;
    EXCEPTION WHEN insufficient_privilege THEN
      n := n + 1;
    END;
  END LOOP;
  RETURN n;
END $fn$;
GRANT EXECUTE ON FUNCTION tt.registry_writes_denied(text) TO PUBLIC;
BEGIN;
SELECT count(*) AS n_registry FROM core.person_relationship_registry \gset
SELECT tt.assert(tt.registry_writes_denied('app_runtime') = 5, 'PM-14a app_runtime is refused INSERT, both kinds of UPDATE, DELETE and TRUNCATE on the registry (42501 each)');
SELECT tt.assert(tt.registry_writes_denied('app_relay') = 5, 'PM-14b app_relay is refused every write to the registry');
SELECT tt.assert(tt.registry_writes_denied('app_reporting') = 5, 'PM-14c app_reporting is refused every write to the registry');
SELECT tt.assert(tt.registry_writes_denied('platform_admin') = 5, 'PM-14d platform_admin is refused every write to the registry');
SELECT tt.assert((SELECT count(*) FROM core.person_relationship_registry) = :n_registry, 'PM-14e after every attempt the registry has exactly the rows it had');
ROLLBACK;
SELECT tt.assert(NOT has_table_privilege('public', 'core.person_relationship_registry', 'SELECT') AND NOT has_table_privilege('public', 'core.person_relationship_registry', 'INSERT') AND NOT has_table_privilege('public', 'core.person_relationship_registry', 'UPDATE') AND NOT has_table_privilege('public', 'core.person_relationship_registry', 'DELETE') AND NOT has_table_privilege('public', 'core.person_relationship_registry', 'TRUNCATE'), 'PM-14f PUBLIC has no privilege at all on the registry');
SELECT tt.assert((SELECT bool_and(NOT has_table_privilege(r, 'core.person_relationship_registry', p)) FROM unnest(ARRAY['app_runtime', 'app_relay', 'app_reporting', 'platform_admin']) r, unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p), 'PM-14g no application role holds INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES or TRIGGER on the registry (privilege catalogue)');
SELECT tt.assert((SELECT bool_and(NOT has_column_privilege(r, 'core.person_relationship_registry', a, 'UPDATE') AND NOT has_column_privilege(r, 'core.person_relationship_registry', a, 'INSERT')) FROM unnest(ARRAY['app_runtime', 'app_relay', 'app_reporting', 'platform_admin']) r, unnest(ARRAY['classification', 'handling', 'ref_table', 'ref_column', 'pk_column']) a), 'PM-14h no runtime role holds a column-level INSERT or UPDATE privilege on the registry either');
SELECT tt.assert((SELECT c.relowner = 'app_migrator'::regrole AND cardinality(c.relacl) = 3 FROM pg_class c WHERE c.oid = 'core.person_relationship_registry'::regclass) AND (SELECT count(*) FROM pg_attribute WHERE attrelid = 'core.person_relationship_registry'::regclass AND attacl IS NOT NULL) = 0, 'PM-14i the registry is owned by app_migrator, its ACL has exactly three entries (owner, app_runtime read, platform_admin read) and no column ACL exists');
SELECT tt.assert((SELECT bool_and(NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole AND NOT rolcreatedb) FROM pg_roles WHERE rolname IN ('app_migrator', 'app_runtime', 'app_relay', 'app_reporting', 'platform_admin')) AND (SELECT count(*) FROM pg_auth_members WHERE roleid = 'app_migrator'::regrole) = 0 AND (SELECT count(*) FROM pg_auth_members WHERE member = 'app_migrator'::regrole) = 0, 'PM-14j the five application roles cannot log in, are not superusers, do not bypass RLS, cannot create roles or databases, and nobody is a member of app_migrator: only the migration runner becomes the owner');
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.assert(NOT pg_has_role('app_runtime', 'app_migrator', 'USAGE') AND NOT pg_has_role('app_runtime', 'app_migrator', 'MEMBER') AND NOT pg_has_role('app_runtime', 'platform_admin', 'MEMBER') AND NOT pg_has_role('app_relay', 'app_migrator', 'MEMBER') AND NOT pg_has_role('app_reporting', 'app_migrator', 'MEMBER') AND NOT pg_has_role('platform_admin', 'app_migrator', 'MEMBER'), 'PM-14k no application role is a member of the table owner: the runtime cannot become app_migrator (catalogue proof; the refusal of SET ROLE itself is proved from a real login session in RP-tests, because this SQL file runs in a superuser session where SET ROLE is not refused)');
SELECT tt.expect_sqlstate($q$ALTER TABLE core.person_relationship_registry DISABLE TRIGGER ALL$q$, '42501', 'PM-14l the runtime cannot disable the registry triggers (not the owner)');
SELECT tt.expect_sqlstate($q$ALTER TABLE core.person_relationship_registry ADD COLUMN zz text$q$, '42501', 'PM-14m the runtime cannot alter the registry table');
SELECT tt.expect_sqlstate($q$DROP TABLE core.person_relationship_registry CASCADE$q$, '42501', 'PM-14n the runtime cannot drop the registry');
SELECT tt.expect_sqlstate($q$CREATE FUNCTION core.zz_registry_writer() RETURNS void LANGUAGE sql AS 'DELETE FROM core.person_relationship_registry'$q$, '42501', 'PM-14o the runtime cannot create a function in schema core');
SELECT tt.expect_sqlstate($q$SELECT set_config('session_replication_role', 'replica', true)$q$, '42501', 'PM-14p the runtime cannot switch off triggers for its session (session_replication_role is superuser-only)');
GRANT DELETE ON core.person_relationship_registry TO app_runtime;
RESET ROLE;
SELECT tt.assert(NOT has_table_privilege('app_runtime', 'core.person_relationship_registry', 'DELETE'), 'PM-14q the runtime cannot grant itself DELETE: it holds no grant option, so PostgreSQL grants nothing (a warning, no change)');
ROLLBACK;
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core' AND p.prosecdef AND p.prosrc ILIKE '%person_relationship_registry%') = 0, 'PM-14r no SECURITY DEFINER function of schema core mentions the registry: there is no privileged path to write it');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'core.person_relationship_registry'::regclass AND NOT t.tgisinternal) = 1, 'PM-14s the registry has exactly one user trigger (the INSERT guard of 0012): nothing else is attached to it');
-- history is protected too: even the owner path cannot delete a registry row that a transfer ledger row refers to
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'registry history', :'M1', :'M2', :'M3') AS op \gset
RESET ROLE;
SELECT tt.expect_sqlstate($q$DELETE FROM core.person_relationship_registry WHERE ref_table = 'zz_activity'$q$, '23503', 'PM-14t the owner path cannot delete a registry row that the transfer ledger refers to (foreign key)');
ROLLBACK;

-- ================================================================ PM-15 what the session actor is (follow-up F-5: verified assertions since migration 0017)
BEGIN; SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.as_actor('00000000-0000-7000-8000-00000000dead');
SELECT tt.assert(core.current_actor_id() = '00000000-0000-7000-8000-00000000dead', 'PM-15a a validly signed assertion makes its actor the session actor, even for an id that belongs to no user: identity is proven by the issuer, entitlement is a separate check');
SELECT tt.expect_sqlstate($q$SELECT core.person_merge_propose('00000000-0000-7000-8000-0000000c1001', '00000000-0000-7000-8000-0000000c1002', 'ghost actor', 'key-pm-15b-00001')$q$, '42501', 'PM-15b a verified actor that holds no person.merge is refused by the permission check');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M2')) = 'OK' AND core.current_actor_id() = :'M2', 'PM-15c-1 control: with the issuer''s help a session can move from one verified actor to another (that is what the issuer is for)');
SELECT set_config('app.actor_assertion', '', true);
SELECT set_config('app.actor_id', :'M3', true);
SELECT tt.assert(core.current_actor_id() IS NULL, 'PM-15c-2 a session that only writes the old setting (app.actor_id) or clears the new one has NO actor: the claim path is closed');
SELECT tt.expect_sqlstate($q$SELECT core.person_merge_propose('00000000-0000-7000-8000-0000000c1001', '00000000-0000-7000-8000-0000000c1002', 'claimed only', 'key-pm-15c-00001')$q$, '42501', 'PM-15c-3 a merge proposal with a claimed (unsigned) actor is refused');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'M1'); COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.assert(core.current_actor_id() IS NULL, 'PM-15d the actor is transaction-local: the next transaction on the same connection starts with no actor (nothing leaks across pooled connections)');
ROLLBACK;

-- ================================================================ PM-16 the constraints Prisma cannot represent are enforced by PostgreSQL (SQL is authoritative, ADR-29)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'sql only constraints', :'M1', :'M2', :'M3') AS op \gset
SELECT id AS mid FROM core.person_merges WHERE merged_id = :'S' \gset
RESET ROLE;
SELECT core.set_tenant(:'B');
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'QB1', :'B', 'B person');

SELECT core.set_tenant(:'A');
ALTER TABLE core.person_merge_operations DISABLE TRIGGER USER;
ALTER TABLE core.person_unmerge_operations DISABLE TRIGGER USER;
ALTER TABLE core.persons DISABLE TRIGGER USER;
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint) VALUES (%L, %L, %L, 'x reason', 'key-pm-16a-00001', 'APPROVED', %L, %L, 'f')$q$, :'A', :'O', :'U', :'M1', :'UB1'), '23503', '%person_merge_operations_tenant_id_approved_by_fkey%', 'PM-16a FK person_merge_operations.approved_by refuses a user of another tenant (composite FK with tenant_id)');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by, merge_id) VALUES (%L, %L, %L, 'x reason', 'key-pm-16b-00001', 'EXECUTED', %L, %L, 'f', %L, %L)$q$, :'A', :'O', :'U', :'M1', :'M2', :'UB1', :'mid'), '23503', '%person_merge_operations_tenant_id_executed_by_fkey%', 'PM-16b FK person_merge_operations.executed_by refuses a user of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by, merge_id) VALUES (%L, %L, %L, 'x reason', 'key-pm-16c-00001', 'EXECUTED', %L, %L, 'f', %L, gen_random_uuid())$q$, :'A', :'O', :'U', :'M1', :'M2', :'M3'), '23503', '%person_merge_operations_tenant_id_merge_id_fkey%', 'PM-16c FK person_merge_operations.merge_id refuses a merge record that does not exist');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by, merge_id, reversed_by, reversed_at, reversal_reason) VALUES (%L, %L, %L, 'x reason', 'key-pm-16d-00001', 'REVERSED', %L, %L, 'f', %L, %L, %L, now(), 'reason here')$q$, :'A', :'O', :'U', :'M1', :'M2', :'M3', :'mid', :'UB1'), '23503', '%person_merge_operations_tenant_id_reversed_by_fkey%', 'PM-16d FK person_merge_operations.reversed_by refuses a user of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by, merge_id) VALUES (%L, %L, %L, 'x reason', 'key-pm-16e-00001', 'EXECUTED', %L, %L, 'f', %L, %L)$q$, :'A', :'S', :'U', :'M1', :'M2', :'M3', :'mid'), '23505', '%person_merge_ops_live_source_uq%', 'PM-16e the partial unique index allows one EXECUTED merge per source person');
SELECT tt.expect_message(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-16f-00001', 'APPROVED', %L, %L, 'f')$q$, :'A', :'op', :'S', :'T', :'M4', :'UB1'), '23503', '%person_unmerge_operations_tenant_id_approved_by_fkey%', 'PM-16f FK person_unmerge_operations.approved_by refuses a user of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, executed_by) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-16g-00001', 'EXECUTED', %L, %L, 'f', %L)$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'UB1'), '23503', '%person_unmerge_operations_tenant_id_executed_by_fkey%', 'PM-16g FK person_unmerge_operations.executed_by refuses a user of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, status, proposed_by, approved_by, approval_fingerprint, rejected_by, rejected_at, rejection_reason) VALUES (%L, %L, %L, %L, 'x reason', 'key-pm-16h-00001', 'REJECTED', %L, %L, 'f', %L, now(), 'blocked here')$q$, :'A', :'op', :'S', :'T', :'M4', :'M1', :'UB1'), '23503', '%person_unmerge_operations_tenant_id_rejected_by_fkey%', 'PM-16h FK person_unmerge_operations.rejected_by refuses a user of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, gen_random_uuid(), %L, %L, 'x reason', 'key-pm-16i-00001', %L)$q$, :'A', :'S', :'T', :'M4'), '23503', '%person_unmerge_operations_tenant_id_merge_operation_id_fkey%', 'PM-16i FK person_unmerge_operations.merge_operation_id refuses a merge operation that does not exist');
SELECT tt.expect_message(format($q$INSERT INTO core.persons (tenant_id, display_name, status, merged_into) VALUES (%L, 'orphan survivor', 'MERGED', %L)$q$, :'A', :'QB1'), '23503', '%persons_tenant_id_merged_into_fkey%', 'PM-16j FK persons.merged_into refuses a survivor of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (%L, 'phone twin', '+249944444444')$q$, :'A'), '23505', '%persons_tenant_phone_active_uq%', 'PM-16k the partial unique index allows one ACTIVE person per phone and tenant');
ROLLBACK;

-- ================================================================ PM-17 the unmerge table: tenant isolation, privileges, RLS, owner-path immutability
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'tenant isolation of unmerge', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.unmerge_prepare(:'op', 'tenant isolation of unmerge', :'M4', :'M1') AS u1 \gset
SELECT tt.assert((SELECT count(*) FROM core.person_unmerge_operations WHERE id = :'u1') = 1, 'PM-17a tenant A sees its own unmerge operation');
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.person_unmerge_operations) = 0, 'PM-17b tenant B sees no unmerge operation of tenant A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by) VALUES (%L, %L, %L, %L, 'smuggled', 'key-pm-17c-00001', %L)$q$, :'A', :'op', :'S', :'T', :'M1'), '42501', 'PM-17c tenant B context cannot write an unmerge row of tenant A (row-level security)');
RESET ROLE;
SELECT tt.assert(NOT has_table_privilege('public', 'core.person_unmerge_operations', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_unmerge_operations', 'SELECT') AND NOT has_table_privilege('app_relay', 'core.person_unmerge_operations', 'SELECT') AND NOT has_table_privilege('app_reporting', 'core.person_unmerge_operations', 'SELECT') AND has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'SELECT') AND has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'TRUNCATE') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'REFERENCES') AND NOT has_table_privilege('app_runtime', 'core.person_unmerge_operations', 'TRIGGER'), 'PM-17d the runtime may only read and insert unmerge operations; no other role can read them; nobody but the owner can delete or truncate');
SELECT tt.assert(NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'merge_operation_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'source_person_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'target_person_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'reason', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'proposed_by', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'idempotency_key', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.person_unmerge_operations', 'tenant_id', 'UPDATE'), 'PM-17d2 the runtime cannot update the details an unmerge was proposed and approved for');
SELECT tt.assert((SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid = 'core.person_unmerge_operations'::regclass) AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename = 'person_unmerge_operations') = 1, 'PM-17e row-level security is enabled and FORCED on the unmerge table with exactly one policy');
-- the owner path: with the details guard switched off, the tenant of an unmerge operation still cannot move
ALTER TABLE core.person_unmerge_operations DISABLE TRIGGER person_unmerge_operations_guard;
SELECT tt.expect_message(format($q$UPDATE core.person_unmerge_operations SET tenant_id = %L WHERE id = %L$q$, :'B', :'u1'), '23000', '%tenant_id is immutable%', 'PM-17f the tenant of an unmerge operation cannot be changed even when the guard trigger is off (tenant_immutable)');
ROLLBACK;
