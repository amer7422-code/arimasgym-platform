-- 49_authorization_three_person.sql: tests of migration 0010 (owner addendum of 2026-12-01 03:54, applied to dose 1C-2).
-- Rule: for a SENSITIVE role the proposer (assigned_by), the approver (decided_by) and the assignee (user_id) are pairwise distinct.
--   AZ-17a proposer = approver  -> refused      AZ-17b approver = assignee -> refused      AZ-17c/d proposer = assignee -> refused
--   AZ-17e proposer != approver != assignee, all distinct -> accepted (subject to every other rule: scope, no escalation, policy)
-- Enforcement layer under test: the database guard trigger core.role_assignments_guard on real rows of real users, no mocked identities.
-- There is no application layer yet (follow-up F-5), so there is no second layer to test; this file does not claim one.
-- Uses the committed fixtures of 48_authorization.sql (tenant A, users OWN1/OWN2/TRN, the six system roles, custom sensitive role R_C2).
-- Every block rolls back.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set OWN2 '00000000-0000-7000-8000-0000000f0a02'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set TRN  '00000000-0000-7000-8000-0000000f0a06'
\set R_C2 '00000000-0000-7000-8000-0000000b0c02'
\set AS_T1 '00000000-0000-7000-8000-0000000a5b01'
\set AS_T2 '00000000-0000-7000-8000-0000000a5b02'
\set AS_T3 '00000000-0000-7000-8000-0000000a5b03'
\set AS_T4 '00000000-0000-7000-8000-0000000a5b04'
\set AS_T5 '00000000-0000-7000-8000-0000000a5b05'
\set AS_T6 '00000000-0000-7000-8000-0000000a5b06'
\set AS_T7 '00000000-0000-7000-8000-0000000a5b07'

-- test helper: the statement must fail with this SQLSTATE and a message containing this text (so the right rule fired, not another)
CREATE OR REPLACE FUNCTION tt.expect_message(p_sql text, p_sqlstate text, p_like text, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_state text; v_text text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_text = MESSAGE_TEXT;
    IF v_state = p_sqlstate AND v_text LIKE p_like THEN
      RAISE NOTICE 'PASS: %', p_msg;
      RETURN;
    END IF;
    RAISE EXCEPTION 'TEST FAILED (wrong error, got % "%"): %', v_state, v_text, p_msg;
  END;
  RAISE EXCEPTION 'TEST FAILED (expected an error, got none): %', p_msg;
END $$;
GRANT EXECUTE ON FUNCTION tt.expect_message(text, text, text, text) TO PUBLIC;

SELECT id AS r_acc FROM core.roles WHERE tenant_id = :'A' AND system_key = 'accountant' \gset
SELECT id AS r_rec FROM core.roles WHERE tenant_id = :'A' AND system_key = 'reception' \gset

-- ================================================================ AZ-17a proposer = approver
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_T1', :'A', :'TRN', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.expect_message(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_T1'), '23000', '%approver other than the proposer%', 'AZ-17a proposer = approver is refused (23000, the proposer rule fired)');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_T1') = 'PENDING' AND NOT core.has_permission(:'TRN', 'audit.read', NULL), 'AZ-17a2 the refused approval leaves the assignment PENDING and grants nothing');
ROLLBACK;

-- ================================================================ AZ-17b approver = assignee
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_T2', :'A', :'OWN2', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.expect_message(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN2', :'AS_T2'), '23000', '%assignee cannot approve%', 'AZ-17b approver = assignee is refused (23000, the assignee rule fired) although the approver holds role.approve_sensitive');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_T2') = 'PENDING', 'AZ-17b2 the refused approval leaves the assignment PENDING');
ROLLBACK;

-- ================================================================ AZ-17c proposer = assignee, refused at proposal (system role)
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, %L, 'TENANT', %L)$q$, :'AS_T3', :'A', :'OWN1', :'r_acc', :'OWN1'), '23000', '%proposed by its own assignee%', 'AZ-17c proposer = assignee is refused at proposal for a sensitive system role (23000)');
SELECT tt.assert((SELECT count(*) FROM core.role_assignments WHERE id = :'AS_T3') = 0, 'AZ-17c2 no row was created');
-- the same for a custom role flagged sensitive (the rule follows the flag, not the system key)
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, %L, 'TENANT', %L)$q$, :'AS_T3', :'A', :'OWN1', :'R_C2', :'OWN1'), '23000', '%proposed by its own assignee%', 'AZ-17c3 proposer = assignee is refused at proposal for a sensitive custom role');
ROLLBACK;

-- ================================================================ AZ-17d proposer = assignee, refused again at approval
-- A PENDING row that reached the table with triggers disabled (a bootstrap path, as the first owners of the fixtures) is still stopped when approved.
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by) VALUES (:'AS_T4', :'A', :'OWN1', :'r_acc', 'TENANT', 'PENDING', :'OWN1');
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_message(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN2', :'AS_T4'), '23000', '%proposer cannot be the assignee%', 'AZ-17d proposer = assignee is refused at approval even when a different, authorised person approves (23000)');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_T4') = 'PENDING', 'AZ-17d2 the row stays PENDING');
ROLLBACK;

-- ================================================================ AZ-17e the valid case: three distinct identities
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_T5', :'A', :'TRN', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.assert(:'OWN1' <> :'OWN2' AND :'OWN2' <> :'TRN' AND :'OWN1' <> :'TRN', 'AZ-17e precondition: proposer, approver and assignee are three different users');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_T5';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_T5') = 'ACTIVE' AND core.has_permission(:'TRN', 'audit.read', NULL), 'AZ-17e proposer != approver != assignee is eligible: the approval is accepted and the role applies');
ROLLBACK;

-- ================================================================ AZ-17f distinct identities do not bypass the other rules
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_T6', :'A', :'TRN', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'MGR', :'AS_T6'), '42501', 'AZ-17f three distinct people are still refused when the approver lacks role.approve_sensitive (branch manager)');
ROLLBACK;

-- ================================================================ AZ-17g scope of the rule: a non-sensitive role keeps the old rule
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_T7', :'A', :'MGR', :'r_rec', 'TENANT', :'MGR');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_T7') = 'PENDING', 'AZ-17g a non-sensitive role may still be proposed by its assignee (distinctness is required for sensitive roles only; approval is checked separately)');
ROLLBACK;
