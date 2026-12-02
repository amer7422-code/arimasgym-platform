-- 48_authorization.sql: Phase 1C dose 1C-2 (D03 roles, permissions, assignments, scope, approval policy).
-- Exit evidence of the dose: deny-by-default tests. Ids AZ-* and CK-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
-- Fixtures are committed as superuser; every behaviour test runs as app_runtime or platform_admin with a tenant context.
-- The first owner of a tenant has no production bootstrap path yet (open point O-1C2-1), so the two owner assignments below are
-- inserted with triggers disabled (session_replication_role = replica); everything else goes through the guarded lifecycle.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set A2 '00000000-0000-7000-8000-0000000000a2'
\set B1 '00000000-0000-7000-8000-0000000000b1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set OWN2 '00000000-0000-7000-8000-0000000f0a02'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set REC  '00000000-0000-7000-8000-0000000f0a04'
\set ACC  '00000000-0000-7000-8000-0000000f0a05'
\set TRN  '00000000-0000-7000-8000-0000000f0a06'
\set SAL  '00000000-0000-7000-8000-0000000f0a07'
\set CUS  '00000000-0000-7000-8000-0000000f0a08'
\set INV  '00000000-0000-7000-8000-0000000f0a09'
\set LCK  '00000000-0000-7000-8000-0000000f0a0a'
\set DEL  '00000000-0000-7000-8000-0000000f0a0b'
\set MEM  '00000000-0000-7000-8000-0000000f0a0c'
\set OWNB '00000000-0000-7000-8000-0000000f0b01'
\set AS_OWN1 '00000000-0000-7000-8000-0000000a5a01'
\set AS_OWN2 '00000000-0000-7000-8000-0000000a5a02'
\set AS_REC  '00000000-0000-7000-8000-0000000a5a03'
\set AS_MGR  '00000000-0000-7000-8000-0000000a5a04'
\set AS_TRN1 '00000000-0000-7000-8000-0000000a5a05'
\set AS_TRN2 '00000000-0000-7000-8000-0000000a5a06'
\set AS_TRN3 '00000000-0000-7000-8000-0000000a5a07'
\set AS_X    '00000000-0000-7000-8000-0000000a5a08'
\set AS_SAL  '00000000-0000-7000-8000-0000000a5a09'
\set AS_ACC  '00000000-0000-7000-8000-0000000a5a0a'
\set AS_ACC2 '00000000-0000-7000-8000-0000000a5a0b'
\set AS_ACC3 '00000000-0000-7000-8000-0000000a5a0c'
\set AS_ACC4 '00000000-0000-7000-8000-0000000a5a0d'
\set AS_CUS  '00000000-0000-7000-8000-0000000a5a0e'
\set AS_CUS2 '00000000-0000-7000-8000-0000000a5a0f'
\set AS_INV  '00000000-0000-7000-8000-0000000a5a10'
\set AS_LCK  '00000000-0000-7000-8000-0000000a5a11'
\set AS_DEL  '00000000-0000-7000-8000-0000000a5a12'
\set R_C1 '00000000-0000-7000-8000-0000000b0c01'
\set R_C2 '00000000-0000-7000-8000-0000000b0c02'
\set R_C3 '00000000-0000-7000-8000-0000000b0c03'

CREATE OR REPLACE FUNCTION tt.expect_sqlstate(p_sql text, p_state text, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE got text := 'no error';
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    got := SQLSTATE;
  END;
  IF got IS DISTINCT FROM p_state THEN
    RAISE EXCEPTION 'TEST FAILED (expected SQLSTATE %, got %): %', p_state, got, p_msg;
  END IF;
  RAISE NOTICE 'PASS: %', p_msg;
END $$;
CREATE OR REPLACE FUNCTION tt.rows_affected(p_sql text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  EXECUTE p_sql;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;
GRANT EXECUTE ON FUNCTION tt.expect_sqlstate(text, text, text), tt.rows_affected(text) TO PUBLIC;

-- ================================================================ fixtures (committed)
INSERT INTO core.users (id, tenant_id, principal_type, email, status) VALUES
  (:'OWN1', :'A', 'STAFF', 'az-own1@a.test', 'ACTIVE'), (:'OWN2', :'A', 'STAFF', 'az-own2@a.test', 'ACTIVE'),
  (:'MGR',  :'A', 'STAFF', 'az-mgr@a.test',  'ACTIVE'), (:'REC',  :'A', 'STAFF', 'az-rec@a.test',  'ACTIVE'),
  (:'ACC',  :'A', 'STAFF', 'az-acc@a.test',  'ACTIVE'), (:'TRN',  :'A', 'STAFF', 'az-trn@a.test',  'ACTIVE'),
  (:'SAL',  :'A', 'STAFF', 'az-sal@a.test',  'ACTIVE'), (:'CUS',  :'A', 'STAFF', 'az-cus@a.test',  'ACTIVE'),
  (:'INV',  :'A', 'STAFF', 'az-inv@a.test',  'INVITED'), (:'LCK', :'A', 'STAFF', 'az-lck@a.test', 'LOCKED'),
  (:'OWNB', :'B', 'STAFF', 'az-ownb@b.test', 'ACTIVE');
INSERT INTO core.users (id, tenant_id, principal_type, email, status, deleted_at) VALUES (:'DEL', :'A', 'STAFF', 'az-del@a.test', 'ACTIVE', now());
INSERT INTO core.users (id, tenant_id, principal_type, phone_e164, status) VALUES (:'MEM', :'A', 'MEMBER', '+249911100099', 'ACTIVE');

-- the platform provisions the ceiling and the six system roles (tenant A may use everything except user.manage; B only two codes)
BEGIN;
SET LOCAL ROLE platform_admin;
INSERT INTO core.tenant_permissions (tenant_id, permission_code) SELECT :'A', code FROM core.permissions WHERE code <> 'user.manage';
INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES (:'B', 'branch.read'), (:'B', 'role.read');
SELECT core.seed_system_roles(:'A');
SELECT core.seed_system_roles(:'B');
COMMIT;

SELECT (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'owner')          AS r_owner,
       (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'branch_manager') AS r_mgr,
       (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'reception')      AS r_rec,
       (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'trainer')        AS r_trn,
       (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'accountant')     AS r_acc,
       (SELECT id FROM core.roles WHERE tenant_id = :'A' AND system_key = 'sales')          AS r_sales,
       (SELECT id FROM core.roles WHERE tenant_id = :'B' AND system_key = 'owner')          AS rb_owner \gset

BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES
  (:'AS_OWN1', :'A', :'OWN1', :'r_owner', 'TENANT', 'ACTIVE', :'OWN1', :'OWN1', now()),
  (:'AS_OWN2', :'A', :'OWN2', :'r_owner', 'TENANT', 'ACTIVE', :'OWN1', :'OWN1', now());
COMMIT;

-- ================================================================ AZ-01 isolation
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.roles) = 6 AND (SELECT bool_and(tenant_id = :'A'::uuid) FROM core.roles), 'AZ-01a tenant A sees only its six system roles');
SELECT tt.assert((SELECT count(*) FROM core.role_assignments) = 2 AND (SELECT count(*) FROM core.approval_policies) = 1 AND (SELECT count(*) FROM core.tenant_permissions) = 12, 'AZ-01b tenant A sees its 2 assignments, 1 approval policy and a 12-code ceiling');
SELECT tt.assert((SELECT bool_and(tenant_id = :'A'::uuid) FROM core.role_permissions) AND (SELECT count(*) FROM core.role_permissions) > 0, 'AZ-01c tenant A sees only its own role permissions');
SELECT tt.expect_error(format($q$INSERT INTO core.roles (tenant_id, kind, name_en) VALUES (%L, 'CUSTOM', 'intruder')$q$, :'B'), 'AZ-01d tenant A cannot create a role in tenant B');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.assert((SELECT count(*) FROM core.roles) = 0 AND (SELECT count(*) FROM core.role_permissions) = 0 AND (SELECT count(*) FROM core.role_assignments) = 0 AND (SELECT count(*) FROM core.tenant_permissions) = 0 AND (SELECT count(*) FROM core.approval_policies) = 0 AND (SELECT count(*) FROM core.role_assignment_branches) = 0, 'AZ-01e no tenant context -> nothing readable (fail closed)');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.roles) = 6 AND (SELECT count(*) FROM core.roles WHERE tenant_id = :'A') = 0 AND (SELECT count(*) FROM core.role_assignments) = 0, 'AZ-01f tenant B sees its own six roles and none of A');
COMMIT;

-- ================================================================ AZ-02 / AZ-03 the catalogue and the ceiling are read-only for the runtime
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.permissions) = 13, 'AZ-02a app_runtime reads the 13-code catalogue (day-one 11 + person.merge + resource.hold.release)');
SELECT tt.expect_error($q$INSERT INTO core.permissions (code, description) VALUES ('x.y', 'forged')$q$, 'AZ-02b app_runtime cannot add a permission code');
SELECT tt.expect_error($q$UPDATE core.permissions SET sensitive = false WHERE code = 'role.manage'$q$, 'AZ-02c app_runtime cannot make a permission non-sensitive');
SELECT tt.expect_error('DELETE FROM core.permissions', 'AZ-02d app_runtime cannot delete permissions');
SELECT tt.expect_error(format($q$INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES (%L, 'user.manage')$q$, :'A'), 'AZ-03a a tenant cannot raise its own ceiling');
SELECT tt.expect_error('DELETE FROM core.tenant_permissions', 'AZ-03b a tenant cannot lower its own ceiling');
SELECT tt.expect_error($q$INSERT INTO core.approval_policies (tenant_id, action_permission, approver_permission) VALUES ('00000000-0000-7000-8000-00000000000a', 'role.read', 'audit.read')$q$, 'AZ-03c a tenant cannot write its own approval policy');
COMMIT;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_error($q$INSERT INTO core.permissions (code, description) VALUES ('x.y', 'forged')$q$, 'AZ-02e platform_admin cannot edit the catalogue at runtime (it changes only by migration)');
SELECT tt.assert(tt.rows_affected(format($q$INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES (%L, 'user.manage')$q$, :'A')) = 1, 'AZ-03d platform_admin can raise a tenant ceiling');
COMMIT;
DELETE FROM core.tenant_permissions WHERE tenant_id = :'A' AND permission_code = 'user.manage';

-- ================================================================ AZ-04 system roles are locked for the tenant (positive control: platform_admin can write them)
BEGIN;
INSERT INTO core.tenants (id, slug, legal_name, name_en, reporting_currency) VALUES ('00000000-0000-7000-8000-00000000000c', 'tenant-c-az', 'Tenant C LLC', 'Tenant C', 'SDG');
INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES ('00000000-0000-7000-8000-00000000000c', 'branch.read');
SET LOCAL ROLE app_runtime; SELECT core.set_tenant('00000000-0000-7000-8000-00000000000c');
SELECT tt.expect_sqlstate($q$INSERT INTO core.roles (tenant_id, kind, system_key, name_en, sensitive) VALUES ('00000000-0000-7000-8000-00000000000c', 'SYSTEM', 'trainer', 'Trainer', false)$q$, '42501', 'AZ-04a a tenant cannot create a SYSTEM role (row-level security refuses it)');
RESET ROLE; SET LOCAL ROLE platform_admin;
SELECT tt.assert(tt.rows_affected($q$INSERT INTO core.roles (tenant_id, kind, system_key, name_en, sensitive) VALUES ('00000000-0000-7000-8000-00000000000c', 'SYSTEM', 'trainer', 'Trainer', false)$q$) = 1, 'AZ-04b positive control: platform_admin can create the same SYSTEM role');
RESET ROLE; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) SELECT tenant_id, id, 'branch.read' FROM core.roles WHERE system_key = 'trainer'$q$, '42501', 'AZ-04c a tenant cannot add a permission to a SYSTEM role');
RESET ROLE; SET LOCAL ROLE platform_admin;
SELECT tt.assert(tt.rows_affected($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) SELECT tenant_id, id, 'branch.read' FROM core.roles WHERE system_key = 'trainer' AND tenant_id = '00000000-0000-7000-8000-00000000000c'$q$) = 1, 'AZ-04d positive control: platform_admin can add it');
RESET ROLE; SET LOCAL ROLE app_runtime;
SELECT tt.assert(tt.rows_affected($q$DELETE FROM core.role_permissions WHERE role_id IN (SELECT id FROM core.roles WHERE system_key = 'trainer')$q$) = 0, 'AZ-04e a tenant cannot remove a permission from a SYSTEM role (0 rows visible to DELETE)');
SELECT tt.assert(tt.rows_affected($q$UPDATE core.roles SET name_en = 'Hacked' WHERE system_key = 'trainer'$q$) = 0, 'AZ-04f a tenant cannot rename a SYSTEM role (0 rows visible to UPDATE)');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(tt.rows_affected($q$UPDATE core.roles SET archived_at = now() WHERE system_key = 'owner'$q$) = 0, 'AZ-04g a tenant cannot archive the owner role');
SELECT tt.assert((SELECT count(*) FROM core.roles WHERE name_en = 'Owner' AND archived_at IS NULL) = 1, 'AZ-04h the owner role is untouched');
COMMIT;

-- ================================================================ AZ-05..07 custom roles: tenant-confined, inside the ceiling, sensitive permissions only on sensitive roles
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.roles (id, tenant_id, kind, name_en, name_ar, sensitive) VALUES (:'R_C1', :'A', 'CUSTOM', 'Front desk lead', 'مسؤول الاستقبال', false);
INSERT INTO core.roles (id, tenant_id, kind, name_en, sensitive) VALUES (:'R_C2', :'A', 'CUSTOM', 'Role administrator', true);
INSERT INTO core.roles (id, tenant_id, kind, name_en, sensitive) VALUES (:'R_C3', :'A', 'CUSTOM', 'Temporary', false);
SELECT tt.assert((SELECT count(*) FROM core.roles WHERE kind = 'CUSTOM') = 3, 'AZ-05a a tenant creates custom roles in V1');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.roles (tenant_id, kind, name_en) VALUES (%L, 'CUSTOM', 'Front desk lead')$q$, :'A'), '23505', 'AZ-05b role names are unique per tenant');
UPDATE core.roles SET name_en = 'Front desk lead (renamed)' WHERE id = :'R_C1';
SELECT tt.assert((SELECT name_en FROM core.roles WHERE id = :'R_C1') = 'Front desk lead (renamed)', 'AZ-05c a custom role can be renamed');
SELECT tt.expect_sqlstate(format($q$UPDATE core.roles SET kind = 'SYSTEM' WHERE id = %L$q$, :'R_C1'), '42501', 'AZ-05d the runtime has no UPDATE privilege on kind');
SELECT tt.expect_sqlstate(format($q$UPDATE core.roles SET sensitive = true WHERE id = %L$q$, :'R_C1'), '42501', 'AZ-05e the runtime has no UPDATE privilege on sensitive');
SELECT tt.expect_error('DELETE FROM core.roles', 'AZ-05f nobody deletes roles (archive instead)');
COMMIT;
BEGIN; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$UPDATE core.roles SET sensitive = true WHERE id = %L$q$, :'R_C1'), '23000', 'AZ-05g even a superuser cannot flip sensitive (trigger roles_immutable_fields)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.roles SET kind = 'SYSTEM', system_key = 'sales', sensitive = false WHERE id = %L$q$, :'R_C1'), '23000', 'AZ-05h a custom role cannot be promoted to a SYSTEM role');
COMMIT;

BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (:'A', :'R_C1', 'branch.read'), (:'A', :'R_C1', 'user.read');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions WHERE role_id = :'R_C1') = 2, 'AZ-06a a custom role takes permissions that are inside the tenant ceiling');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, %L, 'user.manage')$q$, :'A', :'R_C1'), '23503', 'AZ-06b a custom role cannot take a permission outside the tenant ceiling (user.manage)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, %L, 'made.up')$q$, :'A', :'R_C1'), '23503', 'AZ-06c an unknown permission code is refused');
SELECT tt.expect_error(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, %L, 'branch.read')$q$, :'A', :'rb_owner'), 'AZ-06d tenant A cannot attach permissions to a role of tenant B');
SELECT tt.assert(tt.rows_affected(format($q$DELETE FROM core.role_permissions WHERE role_id = %L AND permission_code = 'user.read'$q$, :'R_C1')) = 1, 'AZ-06e a permission can be removed from a custom role');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, %L, 'role.manage')$q$, :'A', :'R_C1'), '23000', 'AZ-07a a sensitive permission cannot go on a non-sensitive custom role');
INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (:'A', :'R_C2', 'role.manage');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions WHERE role_id = :'R_C2') = 1, 'AZ-07b the same permission is accepted on a sensitive custom role');
UPDATE core.roles SET archived_at = now() WHERE id = :'R_C3';
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, %L, 'branch.read')$q$, :'A', :'R_C3'), '23000', 'AZ-07c an archived role takes no new permission');
COMMIT;
-- the tenant of tenant B cannot reach the ceiling of A through a custom role either
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
INSERT INTO core.roles (id, tenant_id, kind, name_en) VALUES ('00000000-0000-7000-8000-0000000b0cb1', :'B', 'CUSTOM', 'B custom');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES (%L, '00000000-0000-7000-8000-0000000b0cb1', 'audit.read')$q$, :'B'), '23503', 'AZ-06f tenant B cannot give a custom role a permission outside the ceiling of B');
ROLLBACK;

-- ================================================================ AZ-08 lowering the ceiling removes the permission from every role and from the check
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.has_permission(:'OWN1', 'branch.manage', NULL), 'AZ-08a before: the owner holds branch.manage');
RESET ROLE; SET LOCAL ROLE platform_admin;
DELETE FROM core.tenant_permissions WHERE tenant_id = :'A' AND permission_code = 'branch.manage';
RESET ROLE; SET LOCAL ROLE app_runtime;
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'branch.manage', NULL), 'AZ-08b after lowering the ceiling the owner no longer holds it');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions WHERE permission_code = 'branch.manage') = 0, 'AZ-08c the foreign key cascade removed it from every role');
ROLLBACK;

-- ================================================================ AZ-10 lifecycle of non-sensitive assignments (propose, approve, scope coverage)
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_REC', :'A', :'REC', :'r_rec', 'TENANT', :'OWN1');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_REC') = 'PENDING' AND NOT core.has_permission(:'REC', 'branch.read', NULL), 'AZ-10a a new assignment is PENDING and grants nothing');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'REC', :'AS_REC'), '42501', 'AZ-10b the assignee (reception, no role.assign) cannot approve their own assignment');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_REC';
SELECT tt.assert(core.has_permission(:'REC', 'branch.read', NULL) AND core.has_permission(:'REC', 'user.read', NULL), 'AZ-10c an authorised approver activates it and the permissions apply');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_MGR', :'A', :'MGR', :'r_mgr', 'BRANCHES', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_MGR'), '23000', 'AZ-10d a BRANCHES assignment with no branch cannot be activated');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', :'AS_MGR', :'A1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN1', decided_at = now() WHERE id = :'AS_MGR';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_MGR') = 'ACTIVE', 'AZ-10e for a non-sensitive role the proposer may also approve (documented: only sensitive roles need a second person)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (%L, %L, %L)$q$, :'A', :'AS_MGR', :'A2'), '23000', 'AZ-10f branches cannot be added once the assignment is ACTIVE');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_TRN1', :'A', :'TRN', :'r_trn', 'BRANCHES', :'MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', :'AS_TRN1', :'A1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'MGR', decided_at = now() WHERE id = :'AS_TRN1';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_TRN1') = 'ACTIVE', 'AZ-10g a branch manager scoped to A1 can assign inside A1');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_TRN2', :'A', :'TRN', :'r_trn', 'BRANCHES', :'MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', :'AS_TRN2', :'A1'), (:'A', :'AS_TRN2', :'A2');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_TRN2'), '42501', 'AZ-10h a manager scoped to A1 cannot assign into A2, even if an owner approves');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_TRN3', :'A', :'TRN', :'r_trn', 'TENANT', :'MGR');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_TRN3'), '42501', 'AZ-10i a manager scoped to A1 cannot assign a whole-tenant scope');
UPDATE core.role_assignments SET status = 'REJECTED', decided_by = :'MGR', decided_at = now() WHERE id = :'AS_TRN3';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_TRN3') = 'REJECTED', 'AZ-10j a proposer may withdraw (reject) their own pending assignment');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_X', :'A', :'ACC', :'r_trn', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REJECTED', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'REC', :'AS_X'), '42501', 'AZ-10k someone without role.assign (and not the proposer) cannot reject');
UPDATE core.role_assignments SET status = 'REJECTED', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_X';
UPDATE core.role_assignments SET status = 'REJECTED', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_TRN2';
SELECT tt.assert((SELECT count(*) FROM core.role_assignments WHERE status = 'REJECTED') = 3, 'AZ-10l an authorised person rejects pending assignments');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_SAL', :'A', :'SAL', :'r_sales', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'REC', :'AS_SAL'), '42501', 'AZ-10m an approver without role.assign (reception) cannot activate');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_SAL';
-- custom role: assignable like any role, inside its own permissions only
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_CUS', :'A', :'CUS', :'R_C1', 'TENANT', :'OWN1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_CUS';
SELECT tt.assert(core.has_permission(:'CUS', 'branch.read', NULL) AND NOT core.has_permission(:'CUS', 'user.read', NULL), 'AZ-10n a custom role grants exactly its own permissions (user.read was removed from it)');
-- users that cannot hold power: member, invited, locked, deleted
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'TENANT', %L)$q$, :'A', :'MEM', :'r_rec', :'OWN1'), '23503', 'AZ-10o a MEMBER user cannot be given a staff role (composite FK pins STAFF)');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_INV', :'A', :'INV', :'r_rec', 'TENANT', :'OWN1'), (:'AS_LCK', :'A', :'LCK', :'r_rec', 'TENANT', :'OWN1'), (:'AS_DEL', :'A', :'DEL', :'r_rec', 'TENANT', :'OWN1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id IN (:'AS_INV', :'AS_LCK', :'AS_DEL');
COMMIT;

-- ================================================================ AZ-09 the deny-by-default matrix of core.has_permission
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.has_permission(:'OWN1', 'role.manage', NULL) AND core.has_permission(:'OWN1', 'role.manage', :'A1') AND core.has_permission(:'OWN1', 'role.manage', :'A2'), 'AZ-09a a whole-tenant owner holds a permission at tenant level and in every branch');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'user.manage', NULL), 'AZ-09b a permission outside the ceiling is denied even to the owner');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'no.such', NULL) AND NOT core.has_permission(:'OWN1', NULL, NULL) AND NOT core.has_permission(NULL, 'branch.read', NULL), 'AZ-09c unknown permission, NULL permission and NULL user are denied');
SELECT tt.assert(NOT core.has_permission('00000000-0000-7000-8000-0000000f0fff', 'branch.read', NULL), 'AZ-09d an unknown user is denied');
SELECT tt.assert(NOT core.has_permission(:'ACC', 'branch.read', NULL), 'AZ-09e a user with no active assignment is denied');
SELECT tt.assert(core.has_permission(:'MGR', 'role.assign', :'A1') AND NOT core.has_permission(:'MGR', 'role.assign', :'A2'), 'AZ-09f a branch-scoped manager is allowed in A1 and denied in A2');
SELECT tt.assert(NOT core.has_permission(:'MGR', 'role.assign', NULL), 'AZ-09g a branch-scoped assignment never satisfies a tenant-level action');
SELECT tt.assert(NOT core.has_permission(:'MGR', 'role.manage', :'A1') AND NOT core.has_permission(:'MGR', 'audit.read', :'A2'), 'AZ-09h a role grants only what it contains');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'role.manage', '00000000-0000-7000-8000-0000000000ff'), 'AZ-09i a branch that does not exist is denied even for a whole-tenant owner');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'role.manage', :'B1'), 'AZ-09j a branch of another tenant is denied even for a whole-tenant owner');
SELECT tt.assert(NOT core.has_permission(:'TRN', 'branch.read', :'A2') AND core.has_permission(:'TRN', 'branch.read', :'A1'), 'AZ-09k a rejected assignment grants nothing; the active one grants only its branch');
SELECT tt.assert(NOT core.has_permission(:'INV', 'branch.read', NULL), 'AZ-09l an INVITED user holds nothing even with an active assignment');
SELECT tt.assert(NOT core.has_permission(:'LCK', 'branch.read', NULL), 'AZ-09m a LOCKED user holds nothing even with an active assignment');
SELECT tt.assert(NOT core.has_permission(:'DEL', 'branch.read', NULL), 'AZ-09n a deleted user holds nothing even with an active assignment');
SELECT tt.assert(NOT core.has_permission(:'MEM', 'branch.read', NULL), 'AZ-09o a member user holds nothing');
SELECT tt.assert(core.has_permission(:'SAL', 'branch.read', :'A2'), 'AZ-09p positive control: the sales assignment (whole tenant) works in branch A2');
UPDATE core.users SET status = 'DISABLED' WHERE id = :'REC';
SELECT tt.assert(NOT core.has_permission(:'REC', 'branch.read', NULL), 'AZ-09q disabling a user removes every permission at once');
UPDATE core.users SET status = 'ACTIVE' WHERE id = :'REC';
SELECT tt.assert(core.has_permission(:'CUS', 'branch.read', NULL), 'AZ-09r custom role works before archiving');
UPDATE core.roles SET archived_at = now() WHERE id = :'R_C1';
SELECT tt.assert(NOT core.has_permission(:'CUS', 'branch.read', NULL), 'AZ-09s an archived role grants nothing');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert(NOT core.has_permission(:'OWN1', 'role.manage', NULL) AND NOT core.has_permission(:'OWNB', 'role.manage', NULL), 'AZ-09t tenant B context: a user of A is denied, and B owner holds nothing without an assignment');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate(format($q$SELECT core.has_permission(%L, 'branch.read', NULL)$q$, :'OWN1'), '42501', 'AZ-09u the check raises when there is no tenant context');
COMMIT;

-- ================================================================ AZ-11 sensitive roles: two different people at least (owner decision 3, 0008), an approval policy, the right permissions (M-06)
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_ACC', :'A', :'ACC', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_ACC'), '23000', 'AZ-11a the proposer cannot approve their own sensitive assignment');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'ACC', :'AS_ACC'), '23000', 'AZ-11b the assignee cannot approve their own elevation');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'MGR', :'AS_ACC'), '42501', 'AZ-11c an approver without role.approve_sensitive (branch manager) is refused');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'REC', :'AS_ACC'), '42501', 'AZ-11d an approver without role.approve_sensitive (reception) is refused');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_ACC2', :'A', :'SAL', :'r_acc', 'TENANT', :'MGR');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN2', :'AS_ACC2'), '42501', 'AZ-11e a proposer without role.assign_sensitive is refused even with an owner approving');
-- owner addendum 2026-12-01 03:54 (migration 0010): proposer, approver and assignee are pairwise distinct. A proposer who is also the
-- assignee is refused at once (the full case matrix AZ-17* is in 49_authorization_three_person.sql).
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, %L, 'TENANT', %L)$q$, :'AS_ACC3', :'A', :'OWN1', :'r_acc', :'OWN1'), '23000', 'AZ-11f the proposer cannot be the assignee of a sensitive role (0010; was accepted under 0008)');
SELECT tt.assert(NOT core.has_permission(:'ACC', 'audit.read', NULL), 'AZ-11g until approved the accountant holds nothing');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_ACC';
SELECT tt.assert(core.has_permission(:'ACC', 'audit.read', NULL), 'AZ-11h a second authorised person approves and the accountant role applies');
-- a custom sensitive role follows the same rule
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_CUS2', :'A', :'CUS', :'R_C2', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_CUS2'), '23000', 'AZ-11i a custom role marked sensitive needs the same second approver');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = :'AS_CUS2';
SELECT tt.assert(core.has_permission(:'CUS', 'role.manage', NULL), 'AZ-11j and works once approved by a different person');
COMMIT;
BEGIN; SET LOCAL ROLE platform_admin;
DELETE FROM core.approval_policies WHERE tenant_id = :'A';
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_ACC4', :'A', :'TRN', :'r_acc', 'TENANT', :'OWN1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN2', :'AS_ACC4'), '42501', 'AZ-11k with no approval policy a sensitive assignment is refused (deny by default)');
ROLLBACK;

-- ================================================================ AZ-12 revocation, and the last owner
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = %L, revoked_at = now() WHERE id = %L$q$, :'MGR', :'AS_ACC'), '42501', 'AZ-12a revoking a sensitive assignment needs role.assign_sensitive');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = %L, revoked_at = now() WHERE id = %L$q$, :'REC', :'AS_TRN1'), '42501', 'AZ-12b revoking needs role.assign over the scope');
UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = :'OWN2', revoked_at = now() WHERE id = :'AS_ACC';
SELECT tt.assert(NOT core.has_permission(:'ACC', 'audit.read', NULL), 'AZ-12c after revocation the permission is gone at once');
UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = :'MGR', revoked_at = now() WHERE id = :'AS_TRN1';
SELECT tt.assert(NOT core.has_permission(:'TRN', 'branch.read', :'A1'), 'AZ-12d the manager of A1 revokes an A1 assignment');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = :'OWN1', revoked_at = now() WHERE id = :'AS_OWN2';
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = %L, revoked_at = now() WHERE id = %L$q$, :'OWN1', :'AS_OWN1'), '23000', 'AZ-12e the last active whole-tenant owner cannot be revoked');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
UPDATE core.users SET status = 'LOCKED' WHERE id = :'OWN2';
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = %L, revoked_at = now() WHERE id = %L$q$, :'OWN1', :'AS_OWN1'), '23000', 'AZ-12f a locked second owner does not count as another owner');
ROLLBACK;

-- ================================================================ AZ-13 status machine and immutability (as superuser with a tenant context so the trigger itself is what answers)
BEGIN; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES (%L, %L, %L, 'TENANT', 'ACTIVE', %L, %L, now())$q$, :'A', :'ACC', :'r_rec', :'OWN1', :'OWN2'), '23000', 'AZ-13a an assignment cannot be created ACTIVE');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN2', :'AS_ACC'), '23000', 'AZ-13b REVOKED -> ACTIVE is not a transition');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'PENDING', decided_by = NULL, decided_at = NULL WHERE id = %L$q$, :'AS_SAL'), '23000', 'AZ-13c ACTIVE -> PENDING is not a transition');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET role_id = %L WHERE id = %L$q$, :'r_owner', :'AS_SAL'), '23000', 'AZ-13d the role of an assignment cannot change');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET scope_kind = 'BRANCHES' WHERE id = %L$q$, :'AS_SAL'), '23000', 'AZ-13e the scope kind of an assignment cannot change');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET decided_by = %L WHERE id = %L$q$, :'OWN1', :'AS_SAL'), '23000', 'AZ-13f the approver cannot be rewritten without a status transition');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_TRN3'), '23000', 'AZ-13g REJECTED -> ACTIVE is not a transition');
ROLLBACK;

-- ================================================================ AZ-14 the seed function, platform limits, privileges
BEGIN; SET LOCAL ROLE platform_admin;
SELECT core.seed_system_roles(:'A');
SELECT tt.assert((SELECT count(*) FROM core.roles WHERE tenant_id = :'A' AND kind = 'SYSTEM') = 6, 'AZ-14a seeding twice does not duplicate system roles');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions rp JOIN core.roles r ON r.tenant_id = rp.tenant_id AND r.id = rp.role_id WHERE r.tenant_id = :'B' AND r.system_key = 'owner') = 2, 'AZ-14b a system role gets only permissions inside the tenant ceiling (B owner: 2)');
SELECT tt.assert((SELECT bool_and(sensitive) FROM core.roles WHERE tenant_id = :'A' AND system_key IN ('owner','accountant')) AND NOT (SELECT bool_or(sensitive) FROM core.roles WHERE tenant_id = :'A' AND system_key NOT IN ('owner','accountant') AND kind = 'SYSTEM'), 'AZ-14c exactly owner and accountant are sensitive system roles');
SELECT tt.expect_error($q$UPDATE core.role_assignments SET status = 'ACTIVE'$q$, 'AZ-14d platform_admin cannot write assignments');
SELECT tt.expect_error(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'TENANT', %L)$q$, :'A', :'REC', :'r_rec', :'OWN1'), 'AZ-14e platform_admin cannot create assignments');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_error(format($q$SELECT core.seed_system_roles(%L)$q$, :'A'), 'AZ-14f app_runtime cannot run the seed function');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_error('DELETE FROM core.role_assignments', 'AZ-14g nobody deletes assignments');
SELECT tt.expect_error('DELETE FROM core.role_assignment_branches', 'AZ-14h nobody deletes assignment branches');
SELECT tt.expect_error($q$UPDATE core.role_assignments SET user_id = assigned_by$q$, 'AZ-14i the runtime has no UPDATE privilege on the assignee');
SELECT tt.expect_error('UPDATE core.role_assignment_branches SET created_at = now()', 'AZ-14j assignment branches are insert-only');
COMMIT;

-- ================================================================ AZ-15 structure: every new table is covered
SELECT tt.assert((SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND c.relname IN ('tenant_permissions','roles','role_permissions','role_assignments','role_assignment_branches','approval_policies')
                     AND c.relrowsecurity AND c.relforcerowsecurity) = 6, 'AZ-15a all six tenant tables have RLS enabled and forced');
SELECT tt.assert((SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'core' AND c.relname = 'permissions' AND NOT c.relrowsecurity) = 1, 'AZ-15b the global catalogue has no RLS (it holds no tenant data)');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND NOT t.tgisinternal AND t.tgname IN ('roles_touch','role_assignments_touch','roles_immutable_fields','role_permissions_guard','role_assignment_branches_guard','role_assignments_guard')) = 6, 'AZ-15c the six guard and touch triggers exist');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND NOT t.tgisinternal AND t.tgname LIKE '%\_tenant\_immutable' AND c.relname IN ('tenant_permissions','roles','role_permissions','role_assignments','role_assignment_branches','approval_policies')) = 6, 'AZ-15d every new tenant table has the tenant-immutable trigger');
SELECT tt.assert(NOT has_table_privilege('app_runtime', 'core.permissions', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.tenant_permissions', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.approval_policies', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.role_assignments', 'DELETE') AND NOT has_table_privilege('platform_admin', 'core.role_assignments', 'INSERT'), 'AZ-15e privilege matrix: ceiling, catalogue and policy are not writable by the runtime; assignments are not deletable or writable by the platform');
SELECT tt.assert(NOT has_function_privilege('public', 'core.seed_system_roles(uuid)', 'EXECUTE') AND has_function_privilege('app_runtime', 'core.has_permission(uuid,text,uuid)', 'EXECUTE'), 'AZ-15f function privileges: seed is platform-only, the check is open to the runtime');
SELECT tt.assert((SELECT count(*) FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'core' AND c.relname IN ('roles','role_permissions') AND NOT p.polpermissive) = 4, 'AZ-15g the four RESTRICTIVE system-role-lock policies exist');

-- ================================================================ AZ-15h/AZ-01g/AZ-13h/AZ-14k remaining behaviours named in the PG-05 coverage map
BEGIN; SELECT core.set_tenant(:'A');
SELECT tt.expect_error(format($q$UPDATE core.roles SET tenant_id = %L WHERE id = %L$q$, :'B', :'R_C1'), 'AZ-15h a role cannot be moved to another tenant (trigger roles_tenant_immutable)');
SELECT tt.expect_error(format($q$UPDATE core.role_assignments SET tenant_id = %L WHERE id = %L$q$, :'B', :'AS_SAL'), 'AZ-15i an assignment cannot be moved to another tenant (trigger role_assignments_tenant_immutable)');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.role_assignment_branches) > 0, 'AZ-01g tenant A sees its own assignment branches');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.role_assignment_branches) = 0, 'AZ-01h tenant B sees none of the assignment branches of A');
SELECT tt.expect_error(format($q$INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (%L, %L, %L)$q$, :'A', :'AS_MGR', :'A2'), 'AZ-01i tenant B cannot write an assignment branch of tenant A');
COMMIT;
BEGIN; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'TENANT', %L)$q$, :'A', :'SAL', :'r_sales', :'OWN1'), '23505', 'AZ-13h a second live whole-tenant assignment of the same role to the same user is refused (index role_assignments_live_tenant_uq)');
SELECT tt.assert(tt.rows_affected(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'TENANT', %L)$q$, :'A', :'SAL', :'r_rec', :'OWN1')) = 1, 'AZ-13i positive control: a different role for the same user is accepted');
ROLLBACK;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.assert((SELECT count(*) FROM core.role_assignments) >= 5 AND (SELECT count(*) FROM core.role_assignment_branches) >= 1, 'AZ-14k platform_admin can read assignments and their branches across tenants');
SELECT tt.expect_error(format($q$INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (%L, %L, %L)$q$, :'A', :'AS_MGR', :'A2'), 'AZ-14l platform_admin cannot write assignment branches');
COMMIT;

-- ================================================================ CK-* every new CHECK is violated on purpose and must be the constraint that answers (triggers off, so only CHECKs speak)
BEGIN; SET LOCAL session_replication_role = replica;
SELECT tt.expect_constraint($q$INSERT INTO core.permissions (code, description) VALUES ('Bad Code', 'x')$q$, 'permissions_code_check', 'CK-permissions_code_check a permission code must be resource.action in lower case');
SELECT tt.expect_constraint($q$INSERT INTO core.permissions (code, description) VALUES ('ck.blank', '   ')$q$, 'permissions_description_check', 'CK-permissions_description_check a permission needs a description');
SELECT tt.expect_constraint($q$INSERT INTO core.approval_policies (tenant_id, action_permission, approver_permission) VALUES ('00000000-0000-7000-8000-00000000000a', 'role.read', 'role.read')$q$, 'approval_policies_distinct_check', 'CK-approval_policies_distinct_check an action cannot approve itself');
SELECT tt.expect_constraint($q$INSERT INTO core.roles (tenant_id, kind, name_en) VALUES ('00000000-0000-7000-8000-00000000000a', 'X', 'ck')$q$, 'roles_kind_check', 'CK-roles_kind_check a role is SYSTEM or CUSTOM');
SELECT tt.expect_constraint($q$INSERT INTO core.roles (tenant_id, kind) VALUES ('00000000-0000-7000-8000-00000000000a', 'CUSTOM')$q$, 'roles_name_check', 'CK-roles_name_check a role needs an Arabic or English name');
SELECT tt.expect_constraint($q$INSERT INTO core.roles (tenant_id, kind, system_key, name_en) VALUES ('00000000-0000-7000-8000-00000000000a', 'CUSTOM', 'owner', 'ck')$q$, 'roles_system_key_check', 'CK-roles_system_key_check only SYSTEM roles carry a system key');
SELECT tt.expect_constraint($q$INSERT INTO core.roles (tenant_id, kind, system_key, name_en, sensitive) VALUES ('00000000-0000-7000-8000-00000000000a', 'SYSTEM', 'bogus', 'ck', false)$q$, 'roles_system_key_vocab_check', 'CK-roles_system_key_vocab_check a system key is one of the six');
SELECT tt.expect_constraint($q$INSERT INTO core.roles (tenant_id, kind, system_key, name_en, sensitive) VALUES ('00000000-0000-7000-8000-00000000000a', 'SYSTEM', 'owner', 'ck', false)$q$, 'roles_system_sensitive_check', 'CK-roles_system_sensitive_check owner and accountant are sensitive, the other system roles are not');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by, principal_type) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', '00000000-0000-7000-8000-0000000f0a01', 'MEMBER')$q$, 'role_assignments_principal_check', 'CK-role_assignments_principal_check only staff hold roles');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'X', '00000000-0000-7000-8000-0000000f0a01')$q$, 'role_assignments_scope_kind_check', 'CK-role_assignments_scope_kind_check scope is TENANT or BRANCHES');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', 'X', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a02', now())$q$, 'role_assignments_status_check', 'CK-role_assignments_status_check status is one of four');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', 'PENDING', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a02', now())$q$, 'role_assignments_decided_check', 'CK-role_assignments_decided_check PENDING means nobody has decided yet');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', 'ACTIVE', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a02')$q$, 'role_assignments_decided_at_check', 'CK-role_assignments_decided_at_check a decision carries both the decider and the time');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at, revoked_by, revoked_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', 'ACTIVE', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a02', now(), '00000000-0000-7000-8000-0000000f0a02', now())$q$, 'role_assignments_revoked_check', 'CK-role_assignments_revoked_check only a REVOKED assignment names a revoker');
SELECT tt.expect_constraint($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at, revoked_by) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a04', '00000000-0000-7000-8000-0000000b0c01', 'TENANT', 'REVOKED', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a02', now(), '00000000-0000-7000-8000-0000000f0a02')$q$, 'role_assignments_revoked_at_check', 'CK-role_assignments_revoked_at_check a revocation carries both the revoker and the time');
ROLLBACK;
