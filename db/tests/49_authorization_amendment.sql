-- 49_authorization_amendment.sql: tests of migration 0008 (owner decisions 3 and 4 of 2026-12-01, applied to dose 1C-2).
-- Decision 4 (no escalation): a proposer may grant a role only if they already hold every permission of that role over its scope.
-- Decision 3 (two people at least for a sensitive role) is covered by AZ-11a, AZ-11b, AZ-11f and AZ-11h in 48_authorization.sql.
-- Uses the committed fixtures of 48_authorization.sql (tenant A, users OWN1/OWN2/MGR/REC, the six system roles). Every block rolls back.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set REC  '00000000-0000-7000-8000-0000000f0a04'
\set R_E1 '00000000-0000-7000-8000-0000000b0e01'
\set R_E2 '00000000-0000-7000-8000-0000000b0e02'
\set R_E3 '00000000-0000-7000-8000-0000000b0e03'
\set AS_E1 '00000000-0000-7000-8000-0000000a5e01'
\set AS_E2 '00000000-0000-7000-8000-0000000a5e02'

-- ================================================================ AZ-16 no escalation
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.roles (id, tenant_id, kind, name_en) VALUES (:'R_E1', :'A', 'CUSTOM', 'Esc strong'), (:'R_E2', :'A', 'CUSTOM', 'Esc weak'), (:'R_E3', :'A', 'CUSTOM', 'Esc empty');
INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES
  (:'A', :'R_E1', 'branch.read'), (:'A', :'R_E1', 'branch.manage'),
  (:'A', :'R_E2', 'branch.read'), (:'A', :'R_E2', 'user.read');
SELECT tt.assert(core.has_permission(:'MGR', 'role.assign', :'A1') AND NOT core.has_permission(:'MGR', 'branch.manage', :'A1'), 'AZ-16a precondition: the A1 branch manager may assign roles but does not hold branch.manage');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_E1', :'A', :'REC', :'R_E1', 'BRANCHES', :'MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', :'AS_E1', :'A1');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = %L$q$, :'OWN1', :'AS_E1'), '42501', 'AZ-16b a proposer cannot grant a role holding a permission they lack (branch.manage), even when an owner approves');
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_E1') = 'PENDING' AND NOT core.has_permission(:'REC', 'branch.manage', :'A1'), 'AZ-16b2 the refused escalation grants nothing');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (:'AS_E2', :'A', :'REC', :'R_E2', 'BRANCHES', :'MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', :'AS_E2', :'A1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN1', decided_at = now() WHERE id = :'AS_E2';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = :'AS_E2') = 'ACTIVE', 'AZ-16b3 positive control: the same proposer grants a role whose permissions he holds in that branch');
SELECT tt.assert(NOT core.holds_role_permissions(:'MGR', :'R_E1', :'AS_E1') AND core.holds_role_permissions(:'MGR', :'R_E2', :'AS_E2'), 'AZ-16c holds_role_permissions: false for the stronger role, true for the weaker one');
SELECT tt.assert(core.holds_role_permissions(:'OWN1', :'R_E1', :'AS_E1'), 'AZ-16d a whole-tenant owner covers every permission of a branch-scoped role');
SELECT tt.assert(core.holds_role_permissions(:'REC', :'R_E3', :'AS_E1'), 'AZ-16e a role with no permissions needs nothing (it grants nothing either)');
ROLLBACK;

-- ================================================================ AZ-16f function privileges of the helper
SELECT tt.assert(NOT has_function_privilege('public', 'core.holds_role_permissions(uuid,uuid,uuid)', 'EXECUTE') AND has_function_privilege('app_runtime', 'core.holds_role_permissions(uuid,uuid,uuid)', 'EXECUTE') AND NOT has_function_privilege('platform_admin', 'core.holds_role_permissions(uuid,uuid,uuid)', 'EXECUTE'), 'AZ-16f the helper is executable by the runtime only');
