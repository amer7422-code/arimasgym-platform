-- 54_employee_core.sql: Phase 1C dose 1C-5 (owner authorisation of 2026-12-02 02:15): Employee Core and Department scope.
-- Ids EC-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
--   EC-01 structure       EC-02 departments and positions   EC-03 employee creation   EC-04 lifecycle and soft termination
--   EC-05 branch assignments   EC-06 tenant isolation and RLS   EC-07 constraints (guards off, the CHECKs stand alone)   EC-08 audit
--   EC-09 D-4 merge and unmerge are refused while an employee record exists   EC-10 D-1 department scope of role assignments
-- Real rows, real triggers, real roles (app_runtime, platform_admin). Every block rolls back; nothing committed is left behind.
-- Uses the committed fixtures of 48_authorization.sql (users OWN1, OWN2, MGR, TRN, REC) and 49_person_*.sql (users M1..M5); no existing fixture is changed.
\set ON_ERROR_STOP on
\set A  '00000000-0000-7000-8000-00000000000a'
\set B  '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set A2 '00000000-0000-7000-8000-0000000000a2'
\set B1 '00000000-0000-7000-8000-0000000000b1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set OWN2 '00000000-0000-7000-8000-0000000f0a02'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set TRN  '00000000-0000-7000-8000-0000000f0a06'
\set M1 '00000000-0000-7000-8000-0000000f0a21'
\set M2 '00000000-0000-7000-8000-0000000f0a22'
\set M3 '00000000-0000-7000-8000-0000000f0a23'
\set E1 '00000000-0000-7000-8000-0000000e1001'
\set E2 '00000000-0000-7000-8000-0000000e1002'
\set E3 '00000000-0000-7000-8000-0000000e1003'
\set EB1 '00000000-0000-7000-8000-0000000e1b01'
\set DA  '00000000-0000-7000-8000-0000000e2a01'
\set DB  '00000000-0000-7000-8000-0000000e2a02'
\set DT  '00000000-0000-7000-8000-0000000e2a03'
\set DC  '00000000-0000-7000-8000-0000000e2a04'
\set DBB '00000000-0000-7000-8000-0000000e2b01'
\set PA  '00000000-0000-7000-8000-0000000e3a01'
\set PB  '00000000-0000-7000-8000-0000000e3a02'
\set PBB '00000000-0000-7000-8000-0000000e3b01'
\set EM1 '00000000-0000-7000-8000-0000000e4a01'
\set EM2 '00000000-0000-7000-8000-0000000e4a02'
\set EMB '00000000-0000-7000-8000-0000000e4b01'
\set S '00000000-0000-7000-8000-0000000c1001'
\set T '00000000-0000-7000-8000-0000000c1002'

-- ================================================================ helpers (committed; they create nothing outside the calling transaction)
-- Persons E1..E3 and EB1 (tenant B), plus a catalogue: departments DA (branch A1), DB (branch A2), DT (whole tenant, no branch), DBB (tenant B),
-- positions PA, PB, PBB (tenant B). Call as superuser inside a transaction; leaves the tenant context on A.
CREATE OR REPLACE FUNCTION tt.ec_fixture() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  PERFORM core.set_tenant('00000000-0000-7000-8000-00000000000b');
  INSERT INTO core.persons (id, tenant_id, display_name) VALUES ('00000000-0000-7000-8000-0000000e1b01', '00000000-0000-7000-8000-00000000000b', 'Person of tenant B');
  INSERT INTO core.departments (id, tenant_id, branch_id, code, name_en) VALUES ('00000000-0000-7000-8000-0000000e2b01', '00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000000b1', 'DBB', 'Dept of B');
  INSERT INTO core.positions (id, tenant_id, code, name_en) VALUES ('00000000-0000-7000-8000-0000000e3b01', '00000000-0000-7000-8000-00000000000b', 'PBB', 'Position of B');
  PERFORM core.set_tenant('00000000-0000-7000-8000-00000000000a');
  INSERT INTO core.persons (id, tenant_id, display_name) VALUES
    ('00000000-0000-7000-8000-0000000e1001', '00000000-0000-7000-8000-00000000000a', 'Employee one'),
    ('00000000-0000-7000-8000-0000000e1002', '00000000-0000-7000-8000-00000000000a', 'Employee two'),
    ('00000000-0000-7000-8000-0000000e1003', '00000000-0000-7000-8000-00000000000a', 'Employee three');
  INSERT INTO core.departments (id, tenant_id, branch_id, code, name_en) VALUES
    ('00000000-0000-7000-8000-0000000e2a01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000000a1', 'DA', 'Dept A1'),
    ('00000000-0000-7000-8000-0000000e2a02', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000000a2', 'DB', 'Dept A2'),
    ('00000000-0000-7000-8000-0000000e2a03', '00000000-0000-7000-8000-00000000000a', NULL, 'DT', 'Dept whole tenant');
  INSERT INTO core.positions (id, tenant_id, code, name_en) VALUES
    ('00000000-0000-7000-8000-0000000e3a01', '00000000-0000-7000-8000-00000000000a', 'PA', 'Position A'),
    ('00000000-0000-7000-8000-0000000e3a02', '00000000-0000-7000-8000-00000000000a', 'PB', 'Position B');
END $fn$;
GRANT EXECUTE ON FUNCTION tt.ec_fixture() TO PUBLIC;

-- ================================================================ EC-01 structure, RLS and privileges
SELECT tt.assert((SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND c.relname IN ('departments','positions','employees','employee_branch_assignments','role_assignment_departments')
                     AND c.relrowsecurity AND c.relforcerowsecurity) = 5, 'EC-01a the five new tables have ROW LEVEL SECURITY enabled and FORCED');
SELECT tt.assert((SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND policyname = 'tenant_isolation'
                    AND tablename IN ('departments','positions','employees','employee_branch_assignments','role_assignment_departments')) = 5, 'EC-01b each of them carries a tenant_isolation policy');
SELECT tt.assert((SELECT bool_and(c.relowner = 'app_migrator'::regrole) FROM pg_class c WHERE c.oid IN ('core.departments'::regclass, 'core.positions'::regclass, 'core.employees'::regclass, 'core.employee_branch_assignments'::regclass, 'core.role_assignment_departments'::regclass)), 'EC-01c the migration owner owns all five tables (the runtime owns nothing)');
SELECT tt.assert(NOT has_table_privilege('app_runtime', 'core.employees', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.departments', 'DELETE')
                 AND NOT has_table_privilege('app_runtime', 'core.positions', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.employee_branch_assignments', 'DELETE')
                 AND NOT has_table_privilege('app_runtime', 'core.role_assignment_departments', 'DELETE'), 'EC-01d the runtime has no DELETE on any of them (termination and archiving are soft)');
SELECT tt.assert(NOT has_table_privilege('platform_admin', 'core.employees', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.departments', 'SELECT')
                 AND NOT has_table_privilege('platform_admin', 'core.positions', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.employee_branch_assignments', 'SELECT'), 'EC-01e the platform operator cannot read employee data at all');
SELECT tt.assert(NOT has_column_privilege('app_runtime', 'core.employees', 'person_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.employees', 'employee_no', 'UPDATE')
                 AND NOT has_column_privilege('app_runtime', 'core.employees', 'hire_date', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.employees', 'tenant_id', 'UPDATE')
                 AND has_column_privilege('app_runtime', 'core.employees', 'status', 'UPDATE'), 'EC-01f the runtime cannot rewrite who, which number or since when; it can change status');
SELECT tt.assert((SELECT classification FROM core.person_relationship_registry WHERE ref_schema = 'core' AND ref_table = 'employees' AND ref_column = 'person_id') = 'MERGE_BLOCKING'
                 AND (SELECT count(*) FROM core.unregistered_person_references()) = 0 AND (SELECT count(*) FROM core.stale_person_registry_entries()) = 0, 'EC-01g core.employees.person_id is registered MERGE_BLOCKING and both schema guards stay empty');
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core' AND p.prosecdef) = 6, 'EC-01h still exactly six SECURITY DEFINER functions in core: 1C-5 added none');
SELECT tt.assert((SELECT count(*) FROM pg_indexes WHERE schemaname = 'core' AND indexname IN ('employees_department_idx', 'employees_position_idx')
                    AND indexdef LIKE '%(tenant_id, %' AND indexdef LIKE '%IS NOT NULL%') = 2, 'EC-01i the two partial lookup indexes (employees by department, employees by position) exist and lead with tenant_id');

-- ================================================================ EC-02 departments and positions
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.departments) = 3 AND (SELECT count(*) FROM core.positions) = 2, 'EC-02a the runtime of tenant A sees its own three departments and two positions only');
INSERT INTO core.departments (id, tenant_id, branch_id, parent_id, code, name_ar) VALUES (:'DC', :'A', :'A1', :'DA', 'DC', 'قسم فرعي');
SELECT tt.assert((SELECT status FROM core.departments WHERE id = :'DC') = 'ACTIVE', 'EC-02b a department can be created under a department of the same branch (Arabic name only is enough)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.departments (tenant_id, branch_id, code, name_en) VALUES (%L, %L, 'DA', 'Again')$q$, :'A', :'A1'), '23505', 'EC-02c a department code is unique per tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.departments (tenant_id, branch_id, code, name_en) VALUES (%L, %L, 'XB', 'Branch of the other tenant')$q$, :'A', :'B1'), '23000', '%must be an ACTIVE branch of this tenant%', 'EC-02d a department cannot sit under a branch of another tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.departments (tenant_id, branch_id, parent_id, code, name_en) VALUES (%L, %L, %L, 'XP', 'Parent of another tenant')$q$, :'A', :'A1', :'DBB'), '23000', '%parent department must be an ACTIVE department of this tenant%', 'EC-02e a parent department of another tenant is refused');
SELECT tt.expect_message(format($q$INSERT INTO core.departments (tenant_id, branch_id, parent_id, code, name_en) VALUES (%L, %L, %L, 'XQ', 'Other branch under DA')$q$, :'A', :'A2', :'DA'), '23000', '%same branch%', 'EC-02f a department under a branch department stays in that branch');
SELECT tt.expect_message(format($q$INSERT INTO core.departments (tenant_id, code, name_en, status, archived_at) VALUES (%L, 'XR', 'Born archived', 'ARCHIVED', now())$q$, :'A'), '23000', '%created ACTIVE%', 'EC-02g a department is created ACTIVE');
SELECT tt.expect_sqlstate(format($q$UPDATE core.departments SET code = 'ZZ' WHERE id = %L$q$, :'DA'), '42501', 'EC-02h the runtime cannot change the code of a department (no column privilege)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.departments SET branch_id = %L WHERE id = %L$q$, :'A2', :'DA'), '42501', 'EC-02i the runtime cannot move a department to another branch (no column privilege)');
UPDATE core.departments SET name_en = 'Dept A1 renamed' WHERE id = :'DA';
SELECT tt.assert((SELECT name_en FROM core.departments WHERE id = :'DA') = 'Dept A1 renamed', 'EC-02j a department can be renamed');
SELECT tt.expect_message(format($q$UPDATE core.departments SET status = 'ARCHIVED' WHERE id = %L$q$, :'DA'), '23000', '%ACTIVE child departments%', 'EC-02k a department with an ACTIVE child cannot be archived');
UPDATE core.departments SET status = 'ARCHIVED' WHERE id = :'DC';
SELECT tt.assert((SELECT archived_at IS NOT NULL FROM core.departments WHERE id = :'DC'), 'EC-02l archiving sets archived_at by itself');
SELECT tt.expect_message(format($q$UPDATE core.departments SET status = 'ACTIVE', archived_at = NULL WHERE id = %L$q$, :'DC'), '23000', '%archived department is final%', 'EC-02m an archived department is final');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id, position_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA', :'PA');
SELECT tt.expect_message(format($q$UPDATE core.departments SET status = 'ARCHIVED' WHERE id = %L$q$, :'DA'), '23000', '%live employees%', 'EC-02n a department with a live employee cannot be archived');
SELECT tt.expect_message(format($q$UPDATE core.positions SET status = 'ARCHIVED' WHERE id = %L$q$, :'PA'), '23000', '%held by live employees%', 'EC-02o a position held by a live employee cannot be archived');
UPDATE core.positions SET status = 'ARCHIVED' WHERE id = :'PB';
SELECT tt.assert((SELECT archived_at IS NOT NULL FROM core.positions WHERE id = :'PB'), 'EC-02p an unused position can be archived');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.departments WHERE id = %L$q$, :'DT'), '42501', 'EC-02q the runtime cannot delete a department');
SELECT tt.expect_sqlstate(format($q$UPDATE core.positions SET code = 'ZZ' WHERE id = %L$q$, :'PA'), '42501', 'EC-02r the runtime cannot change the code of a position');
ROLLBACK;
BEGIN; SELECT tt.ec_fixture();
SELECT tt.expect_message(format($q$UPDATE core.departments SET code = 'ZZ' WHERE id = %L$q$, :'DA'), '23000', '%cannot change%', 'EC-02s the guard itself (not only the privilege) refuses a code change');
SELECT tt.expect_error(format($q$DELETE FROM core.departments WHERE id = %L$q$, :'DA'), 'EC-02t even a superuser cannot DELETE a department (append-only trigger)');
SELECT tt.expect_error(format($q$DELETE FROM core.positions WHERE id = %L$q$, :'PA'), 'EC-02u even a superuser cannot DELETE a position (append-only trigger)');
ROLLBACK;

-- ================================================================ EC-03 employee creation
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id, position_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA', :'PA');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (:'EM2', :'A', :'E2', DATE '2026-02-01', :'A2', :'DT');
SELECT tt.assert((SELECT employee_no FROM core.employees WHERE id = :'EM1') = 1 AND (SELECT employee_no FROM core.employees WHERE id = :'EM2') = 2 AND (SELECT status FROM core.employees WHERE id = :'EM1') = 'ACTIVE', 'EC-03a employee numbers come from the tenant sequence (1, 2) and a record starts ACTIVE');
SELECT tt.assert((SELECT count(*) FROM core.employee_branch_assignments WHERE employee_id = :'EM1' AND branch_id = :'A1' AND status = 'ACTIVE' AND started_on = DATE '2026-01-05') = 1, 'EC-03b the primary-branch assignment is created by the database, from the hire date');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (%L, %L, 77, DATE '2026-03-01', %L)$q$, :'A', :'E3', :'A1'), '23000', '%assigned by the database%', 'EC-03c a number supplied by the caller is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-03-01', %L)$q$, :'A', :'E1', :'A1'), '23505', 'EC-03d one live employee record per person and tenant (unique)');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-03-01', %L)$q$, :'A', :'EB1', :'A1'), '23000', '%ACTIVE person of this tenant%', 'EC-03e a person of another tenant cannot be hired (cross-tenant)');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-03-01', %L)$q$, :'A', :'E3', :'B1'), '23000', '%ACTIVE branch of this tenant%', 'EC-03f a branch of another tenant is refused as primary branch');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (%L, %L, DATE '2026-03-01', %L, %L)$q$, :'A', :'E3', :'A1', :'DBB'), '23000', '%ACTIVE department of this tenant%', 'EC-03g a department of another tenant is refused');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id, position_id) VALUES (%L, %L, DATE '2026-03-01', %L, %L)$q$, :'A', :'E3', :'A1', :'PBB'), '23000', '%ACTIVE position of this tenant%', 'EC-03h a position of another tenant is refused');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (%L, %L, DATE '2026-03-01', %L, %L)$q$, :'A', :'E3', :'A1', :'DB'), '23000', '%another branch than the primary branch%', 'EC-03i a department tied to branch A2 is refused for an employee of branch A1');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id, status) VALUES (%L, %L, DATE '2026-03-01', %L, 'ON_LEAVE')$q$, :'A', :'E3', :'A1'), '23000', '%created ACTIVE%', 'EC-03j a record cannot be born ON_LEAVE');
SELECT tt.expect_error(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '1900-01-01', %L)$q$, :'A', :'E3', :'A1'), 'EC-03k an absurd hire date is refused');
-- a MERGED person cannot be hired (only the live person of the pair)
RESET ROLE;
SELECT core.set_tenant(:'A');
SET LOCAL session_replication_role = replica;
UPDATE core.persons SET status = 'MERGED', merged_into = :'E2' WHERE id = :'E3';
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-03-01', %L)$q$, :'A', :'E3', :'A1'), '23000', '%ACTIVE person of this tenant%', 'EC-03l a MERGED person cannot be hired');
ROLLBACK;
-- numbering is per tenant
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1');
SELECT core.set_tenant(:'B');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EMB', :'B', :'EB1', DATE '2026-01-05', :'B1');
SELECT tt.assert((SELECT employee_no FROM core.employees WHERE id = :'EMB') = 1, 'EC-03m tenant B numbers its employees from 1, independent of tenant A');
ROLLBACK;

-- ================================================================ EC-04 lifecycle and soft termination
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id, position_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA', :'PA');
UPDATE core.employees SET status = 'ON_LEAVE' WHERE id = :'EM1';
UPDATE core.employees SET status = 'ACTIVE' WHERE id = :'EM1';
SELECT tt.assert((SELECT status FROM core.employees WHERE id = :'EM1') = 'ACTIVE', 'EC-04a ACTIVE <-> ON_LEAVE is allowed both ways');
SELECT tt.expect_constraint(format($q$UPDATE core.employees SET status = 'TERMINATED', termination_reason = 'resigned' WHERE id = %L$q$, :'EM1'), 'employees_terminated_check', 'EC-04b terminating without a date is refused (CHECK)');
SELECT tt.expect_message(format($q$UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date + 5, termination_reason = 'resigned' WHERE id = %L$q$, :'EM1'), '23000', '%cannot be in the future%', 'EC-04c a termination date in the future (branch local date) is refused');
SELECT tt.expect_constraint(format($q$UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-01-01', termination_reason = 'resigned' WHERE id = %L$q$, :'EM1'), 'employees_terminated_after_hire_check', 'EC-04d a termination before the hire date is refused (CHECK)');
SELECT tt.expect_constraint(format($q$UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'x' WHERE id = %L$q$, :'EM1'), 'employees_reason_check', 'EC-04e a termination needs a real reason (3..500 characters)');
SELECT tt.expect_constraint(format($q$UPDATE core.employees SET terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date WHERE id = %L$q$, :'EM1'), 'employees_terminated_check', 'EC-04f a termination date on a record that is not TERMINATED is refused (CHECK)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.employees SET hire_date = DATE '2026-01-06' WHERE id = %L$q$, :'EM1'), '42501', 'EC-04g the runtime cannot change the hire date');
SELECT tt.expect_sqlstate(format($q$UPDATE core.employees SET person_id = %L WHERE id = %L$q$, :'E2', :'EM1'), '42501', 'EC-04h the runtime cannot re-point an employee record to another person');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'resigned at own request' WHERE id = :'EM1';
SELECT tt.assert((SELECT status FROM core.employees WHERE id = :'EM1') = 'TERMINATED' AND (SELECT count(*) FROM core.employees WHERE id = :'EM1') = 1, 'EC-04i termination is soft: the record stays, with its status, date and reason');
SELECT tt.assert((SELECT count(*) FROM core.employee_branch_assignments WHERE employee_id = :'EM1' AND status = 'ACTIVE') = 0 AND (SELECT count(*) FROM core.employee_branch_assignments WHERE employee_id = :'EM1' AND status = 'ENDED' AND ended_on = (now() AT TIME ZONE 'Africa/Cairo')::date) = 1, 'EC-04j terminating ends every live branch assignment at the termination date');
SELECT tt.expect_message(format($q$UPDATE core.employees SET status = 'ACTIVE', terminated_on = NULL, termination_reason = NULL WHERE id = %L$q$, :'EM1'), '23000', '%terminated employee record is final%', 'EC-04k a terminated record cannot be revived');
SELECT tt.expect_message(format($q$UPDATE core.employees SET department_id = %L WHERE id = %L$q$, :'DT', :'EM1'), '23000', '%terminated employee record is final%', 'EC-04l nothing on a terminated record can change');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.employees WHERE id = %L$q$, :'EM1'), '42501', 'EC-04m the runtime cannot delete an employee record');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM2', :'A', :'E1', (now() AT TIME ZONE 'Africa/Cairo')::date, :'A1');
SELECT tt.assert((SELECT employee_no FROM core.employees WHERE id = :'EM2') = 2 AND (SELECT count(*) FROM core.employees WHERE person_id = :'E1') = 2, 'EC-04n a rehire is a NEW record with a NEW number; the old record stays as history');
ROLLBACK;
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1');
SELECT tt.expect_message(format($q$UPDATE core.employees SET hire_date = DATE '2026-01-06' WHERE id = %L$q$, :'EM1'), '23000', '%never change%', 'EC-04o the guard itself refuses a change of hire date');
SELECT tt.expect_message(format($q$UPDATE core.employees SET employee_no = 99 WHERE id = %L$q$, :'EM1'), '23000', '%never change%', 'EC-04p the guard itself refuses a change of employee number');
SELECT tt.expect_error(format($q$DELETE FROM core.employees WHERE id = %L$q$, :'EM1'), 'EC-04q even a superuser cannot DELETE an employee record (append-only trigger)');
SELECT tt.expect_error(format($q$DELETE FROM core.employee_branch_assignments WHERE employee_id = %L$q$, :'EM1'), 'EC-04r even a superuser cannot DELETE a branch assignment (append-only trigger)');
ROLLBACK;

-- ================================================================ EC-05 branch assignments
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on) VALUES (%L, %L, %L, DATE '2026-01-05')$q$, :'A', :'EM1', :'A1'), '23505', 'EC-05a one live assignment per employee and branch');
SELECT tt.expect_message(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on) VALUES (%L, %L, %L, DATE '2026-01-04')$q$, :'A', :'EM1', :'A2'), '23000', '%before the hire date%', 'EC-05b an assignment cannot start before the hire date');
SELECT tt.expect_message(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on) VALUES (%L, %L, %L, DATE '2026-02-01')$q$, :'A', :'EM1', :'B1'), '23000', '%ACTIVE branch of this tenant%', 'EC-05c a branch of another tenant is refused');
SELECT tt.expect_message(format($q$UPDATE core.employees SET primary_branch_id = %L WHERE id = %L$q$, :'A2', :'EM1'), '23000', '%needs an ACTIVE branch assignment%', 'EC-05d the primary branch can move only to a branch the employee is already assigned to');
INSERT INTO core.employee_branch_assignments (id, tenant_id, employee_id, branch_id, started_on) VALUES ('00000000-0000-7000-8000-0000000e5a01', :'A', :'EM1', :'A2', DATE '2026-02-01');
UPDATE core.employees SET primary_branch_id = :'A2' WHERE id = :'EM1';
SELECT tt.assert((SELECT primary_branch_id FROM core.employees WHERE id = :'EM1') = :'A2', 'EC-05e after the assignment exists the primary branch can move');
SELECT tt.expect_message(format($q$UPDATE core.employee_branch_assignments SET status = 'ENDED', ended_on = DATE '2026-03-01' WHERE id = '00000000-0000-7000-8000-0000000e5a01'$q$), '23000', '%primary branch assignment cannot be ended%', 'EC-05f the assignment of the current primary branch cannot be ended while the employee works');
UPDATE core.employee_branch_assignments SET status = 'ENDED', ended_on = DATE '2026-03-01' WHERE employee_id = :'EM1' AND branch_id = :'A1';
SELECT tt.assert((SELECT count(*) FROM core.employee_branch_assignments WHERE employee_id = :'EM1' AND status = 'ENDED') = 1, 'EC-05g the old branch assignment can end once it is no longer the primary one');
SELECT tt.expect_message(format($q$UPDATE core.employee_branch_assignments SET status = 'ACTIVE', ended_on = NULL WHERE employee_id = %L AND branch_id = %L$q$, :'EM1', :'A1'), '23000', '%ended branch assignment is final%', 'EC-05h an ended assignment is final');
SELECT tt.expect_sqlstate(format($q$UPDATE core.employee_branch_assignments SET branch_id = %L WHERE employee_id = %L AND branch_id = %L$q$, :'A1', :'EM1', :'A2'), '42501', 'EC-05i the runtime cannot move an assignment to another branch');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.employee_branch_assignments WHERE employee_id = %L$q$, :'EM1'), '42501', 'EC-05j the runtime cannot delete an assignment');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'contract ended' WHERE id = :'EM1';
SELECT tt.expect_message(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on) VALUES (%L, %L, %L, DATE '2026-04-01')$q$, :'A', :'EM1', :'A1'), '23000', '%terminated employee takes no new branch assignment%', 'EC-05k a terminated employee takes no new assignment');
ROLLBACK;

-- ================================================================ EC-06 tenant isolation and RLS (positive and negative)
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1');
SELECT core.set_tenant(:'B');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EMB', :'B', :'EB1', DATE '2026-01-05', :'B1');
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.employees) = 1 AND (SELECT count(*) FROM core.employees WHERE id = :'EMB') = 0, 'EC-06a POSITIVE: tenant A sees its own employee and not the one of tenant B');
SELECT tt.assert((SELECT count(*) FROM core.employee_branch_assignments) = 1 AND (SELECT count(*) FROM core.departments) = 3 AND (SELECT count(*) FROM core.positions) = 2, 'EC-06b the same holds for assignments, departments and positions');
SELECT tt.assert(tt.rows_affected(format($q$UPDATE core.employees SET status = 'ON_LEAVE' WHERE id = %L$q$, :'EMB')) = 0, 'EC-06c NEGATIVE: tenant A cannot update an employee of tenant B (0 rows)');
SELECT tt.assert(tt.rows_affected(format($q$UPDATE core.departments SET name_en = 'x' WHERE id = %L$q$, :'DBB')) = 0, 'EC-06d NEGATIVE: tenant A cannot update a department of tenant B (0 rows)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-01-05', %L)$q$, :'B', :'EB1', :'B1'), '42501', 'EC-06e NEGATIVE: inside tenant A the runtime cannot write a row of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.departments (tenant_id, code, name_en) VALUES (%L, 'XB', 'x')$q$, :'B'), '42501', 'EC-06f the same for a department');
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.employees) = 1 AND (SELECT count(*) FROM core.employees WHERE id = :'EM1') = 0 AND (SELECT count(*) FROM core.departments) = 1, 'EC-06g POSITIVE: tenant B sees only its own rows');
ROLLBACK;
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1');
RESET ROLE;
SELECT set_config('app.tenant_id', '', true);
SET LOCAL ROLE app_runtime;
SELECT tt.assert((SELECT count(*) FROM core.employees) = 0 AND (SELECT count(*) FROM core.departments) = 0, 'EC-06h NEGATIVE: without a tenant context the runtime sees nothing');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.departments (tenant_id, code, name_en) VALUES (%L, 'XN', 'x')$q$, :'A'), '42501', 'EC-06i NEGATIVE: without a tenant context the runtime cannot write');
RESET ROLE; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.employees$q$, '42501', 'EC-06j NEGATIVE: the platform operator cannot read employees');
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.departments$q$, '42501', 'EC-06k NEGATIVE: the platform operator cannot read departments');
ROLLBACK;

-- ================================================================ EC-07 the CHECK constraints stand alone (guards off: session_replication_role = replica)
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A'); SET LOCAL session_replication_role = replica;
SELECT tt.expect_constraint(format($q$INSERT INTO core.departments (tenant_id, code, name_en) VALUES (%L, 'lower', 'x')$q$, :'A'), 'departments_code_check', 'EC-07a CHECK: a department code is upper case letters, digits, - and _');
SELECT tt.expect_constraint(format($q$INSERT INTO core.departments (tenant_id, code) VALUES (%L, 'NONAME')$q$, :'A'), 'departments_name_check', 'EC-07b CHECK: a department needs a name (Arabic or English)');
SELECT tt.expect_constraint(format($q$INSERT INTO core.departments (tenant_id, code, name_en, status) VALUES (%L, 'ARCH', 'x', 'ARCHIVED')$q$, :'A'), 'departments_archived_check', 'EC-07c CHECK: ARCHIVED and archived_at go together');
SELECT tt.expect_constraint(format($q$INSERT INTO core.departments (id, tenant_id, parent_id, code, name_en) VALUES (%L, %L, %L, 'SELF', 'x')$q$, '00000000-0000-7000-8000-0000000e2a09', :'A', '00000000-0000-7000-8000-0000000e2a09'), 'departments_parent_check', 'EC-07d CHECK: a department is not its own parent');
SELECT tt.expect_constraint(format($q$INSERT INTO core.positions (tenant_id, code, name_en) VALUES (%L, 'bad code', 'x')$q$, :'A'), 'positions_code_check', 'EC-07e CHECK: a position code has the same form');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, status) VALUES (%L, %L, 9001, DATE '2026-01-05', %L, 'FIRED')$q$, :'A', :'E1', :'A1'), 'employees_status_check', 'EC-07f CHECK: the status vocabulary is ACTIVE, ON_LEAVE, TERMINATED');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (%L, %L, 0, DATE '2026-01-05', %L)$q$, :'A', :'E1', :'A1'), 'employees_no_check', 'EC-07g CHECK: an employee number is positive');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (%L, %L, 9002, DATE '1900-01-01', %L)$q$, :'A', :'E1', :'A1'), 'employees_hire_date_check', 'EC-07h CHECK: the hire date is within a sane range');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, status, terminated_on, termination_reason) VALUES (%L, %L, 9003, DATE '2026-02-01', %L, 'TERMINATED', DATE '2026-01-01', 'resigned')$q$, :'A', :'E1', :'A1'), 'employees_terminated_after_hire_check', 'EC-07i CHECK: termination is not before the hire date');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, status, termination_reason) VALUES (%L, %L, 9004, DATE '2026-02-01', %L, 'TERMINATED', 'resigned')$q$, :'A', :'E1', :'A1'), 'employees_terminated_check', 'EC-07j CHECK: TERMINATED needs terminated_on');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, termination_reason) VALUES (%L, %L, 9005, DATE '2026-02-01', %L, 'resigned')$q$, :'A', :'E1', :'A1'), 'employees_reason_check', 'EC-07k CHECK: a reason belongs to a termination only');
SELECT tt.expect_constraint(format($q$INSERT INTO core.departments (tenant_id, code, name_en, status) VALUES (%L, 'BADST', 'x', 'DELETED')$q$, :'A'), 'departments_status_check', 'EC-07t CHECK: the department status vocabulary is ACTIVE, ARCHIVED');
SELECT tt.expect_constraint(format($q$INSERT INTO core.positions (tenant_id, code, name_en, status) VALUES (%L, 'BADST', 'x', 'DELETED')$q$, :'A'), 'positions_status_check', 'EC-07u CHECK: the position status vocabulary is ACTIVE, ARCHIVED');
SELECT tt.expect_constraint(format($q$INSERT INTO core.positions (tenant_id, code) VALUES (%L, 'NONAME')$q$, :'A'), 'positions_name_check', 'EC-07v CHECK: a position needs a name (Arabic or English)');
SELECT tt.expect_constraint(format($q$INSERT INTO core.positions (tenant_id, code, name_en, status) VALUES (%L, 'ARCH', 'x', 'ARCHIVED')$q$, :'A'), 'positions_archived_check', 'EC-07w CHECK: a position is ARCHIVED exactly when it has archived_at');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on, status) VALUES (%L, %L, %L, DATE '2026-02-01', 'PAUSED')$q$, :'A', :'EM1', :'A2'), 'eba_status_check', 'EC-07x CHECK: the branch assignment status vocabulary is ACTIVE, ENDED');
INSERT INTO core.employees (id, tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', 9010, DATE '2026-01-05', :'A1');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on, status) VALUES (%L, %L, %L, DATE '2026-02-01', 'ENDED')$q$, :'A', :'EM1', :'A2'), 'eba_ended_check', 'EC-07l CHECK: ENDED needs ended_on');
SELECT tt.expect_constraint(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on, status, ended_on) VALUES (%L, %L, %L, DATE '2026-02-01', 'ENDED', DATE '2026-01-01')$q$, :'A', :'EM1', :'A2'), 'eba_dates_check', 'EC-07m CHECK: an assignment does not end before it starts');
ROLLBACK;
-- the composite foreign keys stand behind the triggers: a row can never reference another tenant (only OUR guard triggers are off here; the foreign keys stay on)
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
ALTER TABLE core.employees DISABLE TRIGGER employees_guard;
ALTER TABLE core.departments DISABLE TRIGGER departments_guard;
ALTER TABLE core.employee_branch_assignments DISABLE TRIGGER employee_branch_assignments_guard;
INSERT INTO core.employees (id, tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'E1', 9010, DATE '2026-01-05', :'A1');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (%L, %L, 9011, DATE '2026-01-05', %L)$q$, :'A', :'EB1', :'A1'), '23503', 'EC-07n FK: an employee of tenant A cannot reference a person of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (%L, %L, 9012, DATE '2026-01-05', %L)$q$, :'A', :'E2', :'B1'), '23503', 'EC-07o FK: nor a branch of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, department_id) VALUES (%L, %L, 9013, DATE '2026-01-05', %L, %L)$q$, :'A', :'E2', :'A1', :'DBB'), '23503', 'EC-07p FK: nor a department of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employees (tenant_id, person_id, employee_no, hire_date, primary_branch_id, position_id) VALUES (%L, %L, 9014, DATE '2026-01-05', %L, %L)$q$, :'A', :'E2', :'A1', :'PBB'), '23503', 'EC-07q FK: nor a position of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.departments (tenant_id, branch_id, code, name_en) VALUES (%L, %L, 'XFK', 'x')$q$, :'A', :'B1'), '23503', 'EC-07r FK: a department of tenant A cannot sit under a branch of tenant B');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, started_on) VALUES (%L, %L, %L, DATE '2026-02-01')$q$, :'A', :'EM1', :'B1'), '23503', 'EC-07s FK: an assignment cannot name a branch of tenant B');
ROLLBACK;

-- ================================================================ EC-08 audit (F-5): every write leaves a security.* audit row
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'resigned at own request' WHERE id = :'EM1';
RESET ROLE;
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.created' AND actor_id = :'OWN1' AND actor_type = 'USER') = 1, 'EC-08a creating an employee is audited, with the verified actor');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.terminated' AND actor_id = :'OWN1') = 1, 'EC-08b terminating is audited with the new status in the action');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'employee_branch_assignment' AND action = 'security.employee_branch_assignment.created') = 1
                 AND (SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'employee_branch_assignment' AND action = 'security.employee_branch_assignment.ended') = 1, 'EC-08c the automatic branch assignment is audited when created and when ended');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'department' AND action = 'security.department.created') = 3
                 AND (SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'position' AND action = 'security.position.created') = 2, 'EC-08d departments and positions are audited when created');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'B' AND resource_id = :'EM1') = 0, 'EC-08e no audit row of tenant A is filed under tenant B');
ROLLBACK;
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES (%L, 'USER', 'security.employee.created', 'employee')$q$, :'A'), '42501', 'EC-08f the runtime cannot write a security audit row itself');
ROLLBACK;

-- ================================================================ EC-09 D-4: merge and unmerge are refused while an employee record exists
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.assert(core.person_merge_blockers(:'A', :'S') = ARRAY[]::text[], 'EC-09a with no employee record nothing blocks a person (empty list)');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'S', DATE '2026-01-05', :'A1');
SELECT tt.assert(core.person_merge_blockers(:'A', :'S') = ARRAY['core.employees']::text[] AND core.person_merge_blockers(:'A', :'T') = ARRAY[]::text[], 'EC-09b a person with an employee record is reported as blocked by core.employees');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'merge a person who is an employee', 'key-ec-09-op-0001')$q$, :'S', :'T'), '23000', '%employee record exists%', 'EC-09c REJECTED: a merge cannot be proposed when the SOURCE has an employee record');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'merge into a person who is an employee', 'key-ec-09-op-0002')$q$, :'T', :'S'), '23000', '%employee record exists%', 'EC-09d REJECTED: nor when the TARGET has one');
SELECT tt.assert((SELECT count(*) FROM core.person_merge_operations) = 0 AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE', 'EC-09e the refusals left no operation behind and both persons ACTIVE');
RESET ROLE; SELECT core.set_tenant(:'A');
SET LOCAL session_replication_role = replica;
UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'resigned' WHERE id = :'EM1';
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_merge_propose(%L, %L, 'a terminated employee still blocks', 'key-ec-09-op-0003')$q$, :'S', :'T'), '23000', '%employee record exists%', 'EC-09f REJECTED: a TERMINATED employee record still blocks (any record, live or not)');
ROLLBACK;
-- an open merge operation blocks creating an employee record (the other direction)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'open operation blocks hiring', 'key-ec-09-op-0004') AS op \gset
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-01-05', %L)$q$, :'A', :'S', :'A1'), '23000', '%open merge operation%', 'EC-09g a person inside an open merge operation cannot be hired (source)');
SELECT tt.expect_message(format($q$INSERT INTO core.employees (tenant_id, person_id, hire_date, primary_branch_id) VALUES (%L, %L, DATE '2026-01-05', %L)$q$, :'A', :'T', :'A1'), '23000', '%open merge operation%', 'EC-09h nor the target');
ROLLBACK;
-- a record that appears AFTER the proposal (guards off to simulate it) still blocks approval and execution
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'record appears after the proposal', 'key-ec-09-op-0005') AS op \gset
RESET ROLE; SELECT core.set_tenant(:'A');
SET LOCAL session_replication_role = replica;
INSERT INTO core.employees (id, tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'T', 9020, DATE '2026-01-05', :'A1');
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M2');
SELECT tt.expect_message(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), '23000', '%employee record exists%', 'EC-09i REJECTED: approval re-checks, so a record created after the proposal blocks it');
SELECT tt.assert((SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'PROPOSED' AND (SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE', 'EC-09j the operation stays PROPOSED, nobody was merged');
ROLLBACK;
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'record appears after the approval', 'key-ec-09-op-0006') AS op \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op');
RESET ROLE; SELECT core.set_tenant(:'A');
SET LOCAL session_replication_role = replica;
INSERT INTO core.employees (id, tenant_id, person_id, employee_no, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'T', 9021, DATE '2026-01-05', :'A1');
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M3');
SELECT tt.expect_message(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), '23000', '%employee record exists%', 'EC-09k REJECTED: execution re-checks, so a record created after the approval blocks it');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'ACTIVE' AND (SELECT count(*) FROM core.person_merges) = 0, 'EC-09l no merge record exists and the source is still ACTIVE');
RESET ROLE; SELECT core.set_tenant(:'A');
SELECT tt.expect_message(format($q$INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (%L, %L, %L, %L, 'written directly')$q$, :'A', :'T', :'S', :'M3'), '23000', '%employee record exists%', 'EC-09m REJECTED: the person_merges record itself cannot be written either (last door of a merge)');
ROLLBACK;
-- unmerge: an executed merge, then an employee record on the survivor, then every unmerge door is closed
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'merge first, hire later', 'key-ec-09-op-0007') AS op \gset
SELECT tt.as_actor(:'M2');
SELECT core.person_merge_approve(:'op');
SELECT tt.as_actor(:'M3');
SELECT tt.assert(core.person_merge_execute(:'op') = 'EXECUTED', 'EC-09n control: with no employee record the merge executes as before');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES (:'EM1', :'A', :'T', DATE '2026-01-05', :'A1');
SELECT tt.as_actor(:'M1');
SELECT tt.expect_message(format($q$SELECT core.person_unmerge_propose(%L, 'unmerge while the survivor is an employee', 'key-ec-09-un-0001')$q$, :'op'), '23000', '%employee record exists%', 'EC-09o REJECTED: an unmerge cannot be proposed while the survivor has an employee record');
RESET ROLE; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = %L$q$, :'S'), '23000', 'EC-09p REJECTED: reactivating a MERGED person directly is refused (by the existing persons guard of 0011)');
ALTER TABLE core.persons DISABLE TRIGGER persons_guard;
SELECT tt.expect_message(format($q$UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = %L$q$, :'S'), '23000', '%employee record exists%', 'EC-09p2 REJECTED: with that older guard switched off the 1C-5 guard still refuses the reactivation (second, independent door)');
ALTER TABLE core.persons ENABLE TRIGGER persons_guard;
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'S') = 'MERGED', 'EC-09q the merged person is still MERGED after every refused door');
ROLLBACK;
-- the registry itself
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate($q$UPDATE core.person_relationship_registry SET classification = 'IMMUTABLE_HISTORICAL' WHERE ref_table = 'employees'$q$, '42501', 'EC-09r the runtime cannot reclassify the employee relationship (the block cannot be switched off from the application)');
SELECT tt.expect_sqlstate($q$DELETE FROM core.person_relationship_registry WHERE ref_table = 'employees'$q$, '42501', 'EC-09s nor delete it');
ROLLBACK;

-- ================================================================ EC-10 D-1: DEPARTMENT scope of role assignments
SELECT id AS r_trn FROM core.roles WHERE tenant_id = :'A' AND system_key = 'trainer' \gset
SELECT id AS r_own FROM core.roles WHERE tenant_id = :'A' AND system_key = 'owner' \gset
SELECT min(permission_code) AS p_trn FROM core.role_permissions WHERE tenant_id = :'A' AND role_id = :'r_trn' \gset
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_constraint(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'DEPARTMENTS', %L)$q$, :'A', :'TRN', :'r_trn', :'OWN1'), 'role_assignments_scope_kind_check', 'EC-10a the scope vocabulary is TENANT, BRANCHES, DEPARTMENT (nothing else)');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a01', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'OWN1');
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DA') IS FALSE, 'EC-10b a PENDING department assignment grants nothing');
SELECT tt.expect_message(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a01'$q$, :'OWN1'), '23000', '%needs at least one department%', 'EC-10c a DEPARTMENT assignment with no department cannot be activated');
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6a01', %L)$q$, :'A', :'DBB'), '23000', '%ACTIVE department of this tenant%', 'EC-10d NEGATIVE: a department of another tenant cannot be named');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a01', :'DA');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN1', decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a01';
SELECT tt.assert((SELECT status FROM core.role_assignments WHERE id = '00000000-0000-7000-8000-0000000e6a01') = 'ACTIVE', 'EC-10e an owner (whole tenant) proposes and activates a department assignment');
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DA') IS TRUE, 'EC-10f POSITIVE: the trainer holds the permission inside department DA');
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DB') IS FALSE AND core.has_permission_in_department(:'TRN', :'p_trn', :'DT') IS FALSE, 'EC-10g NEGATIVE: not in another department (DB) nor in a whole-tenant department (DT)');
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DBB') IS FALSE, 'EC-10h NEGATIVE: a department of another tenant answers false, never an error and never true');
SELECT tt.assert(core.has_permission(:'TRN', :'p_trn') IS FALSE AND core.has_permission(:'TRN', :'p_trn', NULL) IS FALSE AND core.has_permission(:'TRN', :'p_trn', :'A1') IS FALSE AND core.has_permission(:'TRN', :'p_trn', :'A2') IS FALSE,
                 'EC-10i NEGATIVE: a department scope never grants a tenant-level or branch-level action (the 3-argument has_permission is unchanged and denies by default)');
SELECT tt.assert(core.has_permission_in_department(:'OWN1', :'p_trn', :'DA') AND core.has_permission_in_department(:'OWN1', :'p_trn', :'DB') AND core.has_permission_in_department(:'OWN1', :'p_trn', :'DT'), 'EC-10j a whole-tenant holder covers every department of the tenant, including a whole-tenant department');
SELECT tt.assert(core.has_permission_in_department(:'MGR', 'role.assign', :'DA') AND NOT core.has_permission_in_department(:'MGR', 'role.assign', :'DB') AND NOT core.has_permission_in_department(:'MGR', 'role.assign', :'DT'),
                 'EC-10k a branch-scoped holder (A1) covers the departments of A1 only; a department with no branch is not covered by a branch scope');
SELECT tt.assert(core.has_permission_in_department(NULL, :'p_trn', :'DA') IS FALSE AND core.has_permission_in_department(:'TRN', NULL, :'DA') IS FALSE AND core.has_permission_in_department(:'TRN', :'p_trn', NULL) IS FALSE AND core.has_permission_in_department(:'TRN', 'no.such.permission', :'DA') IS FALSE, 'EC-10l NULL arguments and an unknown permission answer false');
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6a01', %L)$q$, :'A', :'DB'), '23000', '%only to a PENDING assignment%', 'EC-10m departments cannot be added once the assignment is ACTIVE');
SELECT tt.expect_sqlstate($q$UPDATE core.role_assignment_departments SET department_id = department_id$q$, '42501', 'EC-10n the runtime cannot update an assignment department row');
SELECT tt.expect_sqlstate($q$DELETE FROM core.role_assignment_departments$q$, '42501', 'EC-10o the runtime cannot delete an assignment department row');
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignments (tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES (%L, %L, %L, 'DEPARTMENT', %L)$q$, :'A', :'TRN', :'r_own', :'OWN2'), '23000', '%sensitive role cannot be assigned with DEPARTMENT scope%', 'EC-10p a sensitive role (owner) cannot be given with DEPARTMENT scope');
-- revocation
UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = :'OWN1', revoked_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a01';
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DA') IS FALSE, 'EC-10q a revoked department assignment grants nothing any more');
ROLLBACK;
-- boundaries: who may hand out a department scope
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a02', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a02', :'DB');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a02'$q$, :'OWN1'), '42501', 'EC-10r NEGATIVE: a manager of branch A1 cannot propose a scope on a department of branch A2, even if an owner approves');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a03', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a03', :'DT');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a03'$q$, :'OWN1'), '42501', 'EC-10s NEGATIVE: nor on a whole-tenant department (it belongs to no branch of the manager)');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a04', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a04', :'DA');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'MGR', decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a04';
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DA') IS TRUE, 'EC-10t POSITIVE: the same manager can hand out a department of their own branch A1');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a05', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'OWN1');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a05', :'DA'), (:'A', '00000000-0000-7000-8000-0000000e6a05', :'DB');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = %L, decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a05'$q$, :'MGR'), '42501', 'EC-10u NEGATIVE: an approver must hold the permission over EVERY department of the assignment (A1 only is not enough for DA + DB)');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'OWN2', decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a05';
SELECT tt.assert(core.has_permission_in_department(:'TRN', :'p_trn', :'DB') IS TRUE, 'EC-10v POSITIVE: an owner approves the two-department assignment');
SELECT tt.expect_sqlstate(format($q$UPDATE core.role_assignments SET status = 'REVOKED', revoked_by = %L, revoked_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6a05'$q$, :'MGR'), '42501', 'EC-10w NEGATIVE: a manager of A1 cannot revoke an assignment that also covers a department of A2');
ROLLBACK;
-- tenant isolation of the new table
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a06', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'OWN1');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a06', :'DA');
SELECT tt.assert((SELECT count(*) FROM core.role_assignment_departments) = 1, 'EC-10x POSITIVE: tenant A sees its department assignment rows');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6a06', %L)$q$, :'B', :'DBB'), '23503', 'EC-10y NEGATIVE: inside tenant A the runtime cannot write a row for tenant B (refused by the guard: the assignment of tenant A does not exist in tenant B)');
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.role_assignment_departments) = 0, 'EC-10z NEGATIVE: tenant B sees none of them');
RESET ROLE; SET LOCAL ROLE platform_admin;
SELECT tt.assert((SELECT count(*) FROM core.role_assignment_departments) = 1, 'EC-10za POSITIVE: the platform operator can READ department assignments across tenants (same read-only footing as role_assignments)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6a06', %L)$q$, :'A', :'DA'), '42501', 'EC-10zb NEGATIVE: and cannot write them');
ROLLBACK;

-- ================================================================ EC-11 housekeeping triggers (touch, tenant immutability): superuser, so grants do not mask the triggers
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA');
INSERT INTO core.employee_branch_assignments (id, tenant_id, employee_id, branch_id, started_on) VALUES ('00000000-0000-7000-8000-0000000e5a02', :'A', :'EM1', :'A2', DATE '2026-02-01');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6a07', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'OWN1');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6a07', :'DA');
UPDATE core.departments SET name_en = 'touched', updated_at = '2000-01-01' WHERE id = :'DA';
UPDATE core.positions SET name_en = 'touched', updated_at = '2000-01-01' WHERE id = :'PA';
UPDATE core.employees SET status = 'ON_LEAVE', updated_at = '2000-01-01' WHERE id = :'EM1';
UPDATE core.employee_branch_assignments SET status = 'ENDED', ended_on = DATE '2026-03-01', updated_at = '2000-01-01' WHERE id = '00000000-0000-7000-8000-0000000e5a02';
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.departments WHERE id = :'DA'), 'EC-11a departments_touch overwrites updated_at on UPDATE');
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.positions WHERE id = :'PA'), 'EC-11b positions_touch overwrites updated_at on UPDATE');
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.employees WHERE id = :'EM1'), 'EC-11c employees_touch overwrites updated_at on UPDATE');
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.employee_branch_assignments WHERE id = '00000000-0000-7000-8000-0000000e5a02'), 'EC-11d employee_branch_assignments_touch overwrites updated_at on UPDATE');
-- the tenant of a row never changes; the table guards are switched off here only so that the immutability trigger itself is what answers
ALTER TABLE core.departments DISABLE TRIGGER departments_guard;
ALTER TABLE core.positions DISABLE TRIGGER positions_guard;
ALTER TABLE core.employees DISABLE TRIGGER employees_guard;
ALTER TABLE core.employee_branch_assignments DISABLE TRIGGER employee_branch_assignments_guard;
SELECT tt.expect_message(format($q$UPDATE core.departments SET tenant_id = %L WHERE id = %L$q$, :'B', :'DA'), '23000', '%tenant_id is immutable%', 'EC-11e the tenant of a department is immutable');
SELECT tt.expect_message(format($q$UPDATE core.positions SET tenant_id = %L WHERE id = %L$q$, :'B', :'PA'), '23000', '%tenant_id is immutable%', 'EC-11f the tenant of a position is immutable');
SELECT tt.expect_message(format($q$UPDATE core.employees SET tenant_id = %L WHERE id = %L$q$, :'B', :'EM1'), '23000', '%tenant_id is immutable%', 'EC-11g the tenant of an employee record is immutable');
SELECT tt.expect_message(format($q$UPDATE core.employee_branch_assignments SET tenant_id = %L WHERE id = '00000000-0000-7000-8000-0000000e5a02'$q$, :'B'), '23000', '%tenant_id is immutable%', 'EC-11h the tenant of a branch assignment is immutable');
SELECT tt.expect_message(format($q$UPDATE core.role_assignment_departments SET tenant_id = %L WHERE assignment_id = '00000000-0000-7000-8000-0000000e6a07'$q$, :'B'), '23000', '%tenant_id is immutable%', 'EC-11i the tenant of a department assignment row is immutable');
ROLLBACK;

-- ================================================================ EC-12 (1C-5b) scope-lock protocol, holds_role_permissions on DEPARTMENT scope, audit function properties
--   Single-session checks of structure and authority results. That the locks really serialise two sessions is proved by 55_scope_lock_concurrency.sh (ids LK-*).
BEGIN; SELECT tt.ec_fixture(); SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'core.role_assignments'::regclass AND t.tgname = 'role_assignments_a_scope_lock' AND t.tgtype & 2 = 2 AND t.tgtype & 16 = 16 AND t.tgtype & 1 = 1) = 1,
                 'EC-12a the scope-lock trigger exists on role_assignments: BEFORE, UPDATE, FOR EACH ROW');
SELECT tt.assert((SELECT array_agg(t.tgname::text ORDER BY t.tgname) FROM pg_trigger t WHERE t.tgrelid = 'core.role_assignments'::regclass AND NOT t.tgisinternal AND t.tgtype & 16 = 16 AND t.tgname IN ('role_assignments_a_scope_lock', 'role_assignments_department_guard', 'role_assignments_guard'))
                 = ARRAY['role_assignments_a_scope_lock', 'role_assignments_department_guard', 'role_assignments_guard'],
                 'EC-12b PostgreSQL fires BEFORE ROW triggers in name order: the scope lock runs before the department guard and before the authority guard, so the parent row and the scope rows are locked before any authority is read');
SELECT tt.assert((SELECT NOT p.prosecdef AND p.proowner = 'app_migrator'::regrole AND p.prorettype = 'trigger'::regtype AND p.pronargs = 0 AND NOT has_function_privilege('app_runtime', p.oid, 'EXECUTE') AND NOT has_function_privilege('public', p.oid, 'EXECUTE')
                    FROM pg_proc p WHERE p.oid = 'core.role_assignments_scope_lock()'::regprocedure),
                 'EC-12c the scope-lock function is SECURITY INVOKER (no new SECURITY DEFINER), owned by app_migrator, takes no arguments, and cannot be called directly by PUBLIC or the runtime');
SELECT tt.assert((SELECT pg_get_functiondef('core.role_assignment_departments_guard()'::regprocedure) ~ 'role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id FOR UPDATE'
                      AND pg_get_functiondef('core.role_assignment_branches_guard()'::regprocedure) ~ 'role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id FOR UPDATE'),
                 'EC-12d both insert guards (departments, branches) lock the PARENT assignment row FOR UPDATE explicitly, not through the foreign key');
-- the audit function, as it really is in the database (reported in the documentation, section 3 of the 1C-5b authorisation)
SELECT tt.assert((SELECT p.prosecdef AND p.proowner = 'app_migrator'::regrole AND p.pronargs = 0 AND p.prorettype = 'trigger'::regtype AND p.proargtypes::text = ''
                         AND p.proconfig = ARRAY['search_path=pg_catalog, pg_temp'] AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
                         AND NOT has_function_privilege('public', p.oid, 'EXECUTE') AND NOT has_function_privilege('app_runtime', p.oid, 'EXECUTE')
                    FROM pg_proc p WHERE p.oid = 'core.person_operation_audit()'::regprocedure),
                 'EC-12e person_operation_audit(): signature () RETURNS trigger, plpgsql, SECURITY DEFINER, owner app_migrator, search_path = pg_catalog, pg_temp, EXECUTE for neither PUBLIC nor app_runtime');
SELECT tt.assert((SELECT p.proacl::text FROM pg_proc p WHERE p.oid = 'core.person_operation_audit()'::regprocedure) = '{app_migrator=X/app_migrator}', 'EC-12f its ACL is exactly {app_migrator=X/app_migrator}');
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core' AND p.prosecdef) = 6, 'EC-12g still exactly six SECURITY DEFINER functions in core: 1C-5b added none');
ROLLBACK;

-- holds_role_permissions on DEPARTMENT scope: department evaluation, no tenant or branch fallback, whole-tenant departments need a whole-tenant holder
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES
  ('00000000-0000-7000-8000-0000000e6b01', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR'),
  ('00000000-0000-7000-8000-0000000e6b02', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR'),
  ('00000000-0000-7000-8000-0000000e6b03', :'A', :'TRN', :'r_trn', 'DEPARTMENT', :'MGR');
INSERT INTO core.role_assignment_departments (tenant_id, assignment_id, department_id) VALUES
  (:'A', '00000000-0000-7000-8000-0000000e6b01', :'DA'),
  (:'A', '00000000-0000-7000-8000-0000000e6b02', :'DA'), (:'A', '00000000-0000-7000-8000-0000000e6b02', :'DB'),
  (:'A', '00000000-0000-7000-8000-0000000e6b03', :'DT');
SELECT tt.assert(core.holds_role_permissions(:'MGR', :'r_trn', '00000000-0000-7000-8000-0000000e6b01') IS TRUE, 'EC-12h POSITIVE: a manager of branch A1 holds every trainer permission inside department DA (a department of A1)');
SELECT tt.assert(core.holds_role_permissions(:'MGR', :'r_trn', '00000000-0000-7000-8000-0000000e6b02') IS FALSE, 'EC-12i NEGATIVE: one department outside the holder authority (DB, branch A2) makes the whole set fail: the check covers EVERY department');
SELECT tt.assert(core.holds_role_permissions(:'MGR', :'r_trn', '00000000-0000-7000-8000-0000000e6b03') IS FALSE, 'EC-12j NEGATIVE: a whole-tenant department (no branch) is not covered by a branch-scoped holder: no broader fallback');
SELECT tt.assert(core.holds_role_permissions(:'OWN1', :'r_trn', '00000000-0000-7000-8000-0000000e6b02') IS TRUE AND core.holds_role_permissions(:'OWN1', :'r_trn', '00000000-0000-7000-8000-0000000e6b03') IS TRUE, 'EC-12k POSITIVE: a whole-tenant holder covers every department, including the whole-tenant one');
SELECT tt.assert(core.holds_role_permissions(:'TRN', :'r_trn', '00000000-0000-7000-8000-0000000e6b01') IS FALSE, 'EC-12l NEGATIVE: a user who holds nothing yet holds nothing for the assignment');
-- a department-scoped holder (DA only) covers DA and nothing else
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'MGR', decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6b01';
SELECT tt.assert(core.holds_role_permissions(:'TRN', :'r_trn', '00000000-0000-7000-8000-0000000e6b01') IS TRUE, 'EC-12m POSITIVE: once active, the department-scoped holder covers a department assignment of DA');
SELECT tt.assert(core.holds_role_permissions(:'TRN', :'r_trn', '00000000-0000-7000-8000-0000000e6b02') IS FALSE AND core.holds_role_permissions(:'TRN', :'r_trn', '00000000-0000-7000-8000-0000000e6b03') IS FALSE,
                 'EC-12n NEGATIVE: and not DB nor the whole-tenant department: a department scope never widens to the tenant or to another department');
SELECT tt.assert(core.has_permission(:'TRN', :'p_trn') IS FALSE AND core.has_permission(:'TRN', :'p_trn', :'A1') IS FALSE AND core.has_permission(:'TRN', :'p_trn', NULL) IS FALSE, 'EC-12o the 3-argument has_permission is unchanged and still denies a DEPARTMENT scope');
ROLLBACK;

-- branches guard: the same rule as departments (parent must still be PENDING with BRANCHES scope)
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, assigned_by) VALUES ('00000000-0000-7000-8000-0000000e6b04', :'A', :'TRN', :'r_trn', 'BRANCHES', :'MGR');
INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (:'A', '00000000-0000-7000-8000-0000000e6b04', :'A1');
UPDATE core.role_assignments SET status = 'ACTIVE', decided_by = :'MGR', decided_at = now() WHERE id = '00000000-0000-7000-8000-0000000e6b04';
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6b04', %L)$q$, :'A', :'A2'), '23000', '%only to a PENDING assignment%', 'EC-12p a branch cannot be added to an assignment that is no longer PENDING');
SELECT tt.expect_message(format($q$INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id) VALUES (%L, '00000000-0000-7000-8000-0000000e6a99', %L)$q$, :'A', :'A2'), '23503', '%assignment not found%', 'EC-12q a branch cannot be added to an assignment that does not exist in this tenant');
SELECT tt.assert(core.has_permission(:'TRN', :'p_trn', :'A1') IS TRUE AND core.has_permission(:'TRN', :'p_trn', :'A2') IS FALSE, 'EC-12r the activated BRANCHES assignment grants A1 and not A2');
ROLLBACK;

-- ================================================================ EC-13 (1C-5b) audit: old_value / new_value for employee department, position, status and branch assignment
BEGIN; SELECT tt.ec_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id, department_id) VALUES (:'EM1', :'A', :'E1', DATE '2026-01-05', :'A1', :'DA');
UPDATE core.employees SET department_id = :'DT' WHERE id = :'EM1';
UPDATE core.employees SET position_id = :'PA' WHERE id = :'EM1';
UPDATE core.employees SET position_id = NULL WHERE id = :'EM1';
UPDATE core.employees SET status = 'ON_LEAVE' WHERE id = :'EM1';
UPDATE core.employees SET status = 'TERMINATED', terminated_on = (now() AT TIME ZONE 'Africa/Cairo')::date, termination_reason = 'resigned at own request' WHERE id = :'EM1';
RESET ROLE;
SELECT tt.assert((SELECT details -> 'old_value' = 'null'::jsonb AND details -> 'new_value' = jsonb_build_object('status', 'ACTIVE', 'primary_branch_id', :'A1'::text, 'department_id', :'DA'::text, 'position_id', NULL)
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.created'),
                 'EC-13a creating an employee: old_value is JSON null and new_value holds status, branch, department and position (position is a JSON null, not a missing key)');
SELECT tt.assert((SELECT count(*) = 1 AND bool_and(details -> 'old_value' = jsonb_build_object('department_id', :'DA'::text) AND details -> 'new_value' = jsonb_build_object('department_id', :'DT'::text))
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.updated' AND details -> 'new_value' ? 'department_id'),
                 'EC-13b a department change records exactly the old and the new department, and only that');
SELECT tt.assert((SELECT count(*) = 1 AND bool_and(details -> 'old_value' = jsonb_build_object('position_id', NULL) AND details -> 'new_value' = jsonb_build_object('position_id', :'PA'::text))
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.updated' AND details -> 'new_value' ->> 'position_id' = :'PA'),
                 'EC-13c a position set from nothing: old_value carries a JSON null for position_id (null handling), new_value the position');
SELECT tt.assert((SELECT count(*) = 1 AND bool_and(details -> 'old_value' = jsonb_build_object('position_id', :'PA'::text) AND details -> 'new_value' = jsonb_build_object('position_id', NULL))
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.updated' AND details -> 'old_value' ->> 'position_id' = :'PA'),
                 'EC-13d a position cleared: new_value carries a JSON null (the key is present, so a cleared value cannot be mistaken for an unchanged one)');
SELECT tt.assert((SELECT details -> 'old_value' = jsonb_build_object('status', 'ACTIVE') AND details -> 'new_value' = jsonb_build_object('status', 'ON_LEAVE') FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.on_leave'),
                 'EC-13e a status change keeps its event name (on_leave) and records the old and the new status');
SELECT tt.assert((SELECT details -> 'old_value' = jsonb_build_object('status', 'ON_LEAVE') AND details -> 'new_value' = jsonb_build_object('status', 'TERMINATED') FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action = 'security.employee.terminated'),
                 'EC-13f termination keeps its event name (terminated) and records the old and the new status');
SELECT tt.assert((SELECT count(*) = 1 AND bool_and(details -> 'old_value' = 'null'::jsonb AND details -> 'new_value' ->> 'status' = 'ACTIVE' AND details -> 'new_value' ->> 'ended_on' IS NULL AND details -> 'new_value' ? 'ended_on')
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'employee_branch_assignment' AND action = 'security.employee_branch_assignment.created'),
                 'EC-13g the automatic branch assignment: created with old_value JSON null and new_value status ACTIVE, ended_on JSON null');
SELECT tt.assert((SELECT count(*) = 1 AND bool_and(details -> 'old_value' = jsonb_build_object('status', 'ACTIVE', 'ended_on', NULL) AND details -> 'new_value' ->> 'status' = 'ENDED' AND details -> 'new_value' ->> 'ended_on' IS NOT NULL)
                    FROM core.audit_log WHERE tenant_id = :'A' AND resource_type = 'employee_branch_assignment' AND action = 'security.employee_branch_assignment.ended'),
                 'EC-13h ending the branch assignment records status ACTIVE to ENDED and ended_on from JSON null to the date');
SELECT tt.assert((SELECT count(*) = 0 FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND details::text ~* 'resigned|reason|display_name|birth'),
                 'EC-13i no termination reason, name or other free text reaches the audit details');
SELECT tt.assert((SELECT count(*) = 0 FROM core.audit_log WHERE tenant_id = :'A' AND resource_type IN ('department', 'position') AND (details ? 'old_value' OR details ? 'new_value')),
                 'EC-13j the other callers of the audit function (departments, positions) write exactly what they wrote before: no old_value or new_value');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'EM1' AND action IN ('security.employee.created', 'security.employee.updated', 'security.employee.on_leave', 'security.employee.terminated')) = 6,
                 'EC-13k the event names are unchanged: created, updated (three), on_leave, terminated');
ROLLBACK;
