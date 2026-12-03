-- 59_trainer_core.sql: Phase 1C dose 1C-8 (owner authorisation of 2026-12-03 03:10; C8-1..C8-9 adopted): Trainer profile core (D14, CAP-D14-01). Migration 0023.
-- Ids TR-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4) and by db/ci/required-test-ids.expected.
--   TR-01 structure, RLS, privileges   TR-02 profile create and shape   TR-03 profile lifecycle   TR-04 employee termination guard (C8-2)
--   TR-05 specialties and links   TR-06 certifications and verification   TR-07 files (photo, evidence)   TR-08 tenant isolation
--   TR-09 audit (F-5)   TR-10 person registry (D-4 still blocks merge)   TR-11 CHECK constraints stand alone (guards off)
-- Real rows, real triggers, real roles (app_runtime, platform_admin). Every block rolls back; nothing committed is left behind.
-- The races (two sessions, both orderings) are in 60_trainer_concurrency.sh.
-- The verified actor comes from the test key of 00_setup.sql (core.assume_actor): it proves the database path only; the production issuer does not exist.
-- Uses the committed fixtures of 48_authorization.sql (users OWN1, MGR, OWNB) and the tenants A and B; the employees and files below are built per block.
\set ON_ERROR_STOP on
\set A  '00000000-0000-7000-8000-00000000000a'
\set B  '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set A2 '00000000-0000-7000-8000-0000000000a2'
\set B1 '00000000-0000-7000-8000-0000000000b1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set OWNB '00000000-0000-7000-8000-0000000f0b01'
\set P1 '00000000-0000-7000-8000-0000000d5101'
\set P2 '00000000-0000-7000-8000-0000000d5102'
\set P3 '00000000-0000-7000-8000-0000000d5103'
\set PB '00000000-0000-7000-8000-0000000d5b01'
\set EM1 '00000000-0000-7000-8000-0000000d5201'
\set EM2 '00000000-0000-7000-8000-0000000d5202'
\set EM3 '00000000-0000-7000-8000-0000000d5203'
\set EMB '00000000-0000-7000-8000-0000000d5b02'
\set T1 '00000000-0000-7000-8000-0000000d5301'
\set T2 '00000000-0000-7000-8000-0000000d5302'
\set T3 '00000000-0000-7000-8000-0000000d5303'
\set TB '00000000-0000-7000-8000-0000000d5b03'
\set S1 '00000000-0000-7000-8000-0000000d5401'
\set S2 '00000000-0000-7000-8000-0000000d5402'
\set SB '00000000-0000-7000-8000-0000000d5b04'
\set L1 '00000000-0000-7000-8000-0000000d5501'
\set C1 '00000000-0000-7000-8000-0000000d5601'
\set C2 '00000000-0000-7000-8000-0000000d5602'
\set FP1 '00000000-0000-7000-8000-0000000d5701'
\set FP2 '00000000-0000-7000-8000-0000000d5702'
\set FP3 '00000000-0000-7000-8000-0000000d5703'
\set FD1 '00000000-0000-7000-8000-0000000d5711'
\set FD2 '00000000-0000-7000-8000-0000000d5712'
\set FPB '00000000-0000-7000-8000-0000000d5b05'
\set H '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'

-- Persons, employees and files of one block. Built as superuser inside the calling transaction; nothing outside it.
-- Files are written with the triggers off (session_replication_role = replica) so that their states are exact; the CHECK constraints still apply.
CREATE OR REPLACE FUNCTION tt.tr_fixture() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  PERFORM core.set_tenant('00000000-0000-7000-8000-00000000000b');
  INSERT INTO core.persons (id, tenant_id, display_name) VALUES ('00000000-0000-7000-8000-0000000d5b01', '00000000-0000-7000-8000-00000000000b', 'Trainer person B');
  INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES ('00000000-0000-7000-8000-0000000d5b02', '00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d5b01', DATE '2026-01-05', '00000000-0000-7000-8000-0000000000b1');
  PERFORM core.set_tenant('00000000-0000-7000-8000-00000000000a');
  INSERT INTO core.persons (id, tenant_id, display_name) VALUES
    ('00000000-0000-7000-8000-0000000d5101', '00000000-0000-7000-8000-00000000000a', 'Trainer one'),
    ('00000000-0000-7000-8000-0000000d5102', '00000000-0000-7000-8000-00000000000a', 'Trainer two'),
    ('00000000-0000-7000-8000-0000000d5103', '00000000-0000-7000-8000-00000000000a', 'Trainer three');
  INSERT INTO core.employees (id, tenant_id, person_id, hire_date, primary_branch_id) VALUES
    ('00000000-0000-7000-8000-0000000d5201', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d5101', DATE '2026-01-05', '00000000-0000-7000-8000-0000000000a1'),
    ('00000000-0000-7000-8000-0000000d5202', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d5102', DATE '2026-01-05', '00000000-0000-7000-8000-0000000000a1'),
    ('00000000-0000-7000-8000-0000000d5203', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d5103', DATE '2026-01-05', '00000000-0000-7000-8000-0000000000a2');
  SET LOCAL session_replication_role = replica;
  INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes, checksum_sha256, available_at) VALUES
    ('00000000-0000-7000-8000-0000000d5701', '00000000-0000-7000-8000-00000000000a', 'PHOTO', 'AVAILABLE', '00000000-0000-7000-8000-00000000000a/00000000-0000-7000-8000-0000000d5701', 'p1.jpg', 'image/jpeg', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now()),
    ('00000000-0000-7000-8000-0000000d5711', '00000000-0000-7000-8000-00000000000a', 'DOCUMENT', 'AVAILABLE', '00000000-0000-7000-8000-00000000000a/00000000-0000-7000-8000-0000000d5711', 'd1.pdf', 'application/pdf', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now()),
    ('00000000-0000-7000-8000-0000000d5712', '00000000-0000-7000-8000-00000000000a', 'DOCUMENT', 'AVAILABLE', '00000000-0000-7000-8000-00000000000a/00000000-0000-7000-8000-0000000d5712', 'd2.pdf', 'application/pdf', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now()),
    ('00000000-0000-7000-8000-0000000d5b05', '00000000-0000-7000-8000-00000000000b', 'PHOTO', 'AVAILABLE', '00000000-0000-7000-8000-00000000000b/00000000-0000-7000-8000-0000000d5b05', 'pb.jpg', 'image/jpeg', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now());
  INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes) VALUES
    ('00000000-0000-7000-8000-0000000d5702', '00000000-0000-7000-8000-00000000000a', 'PHOTO', 'PENDING', '00000000-0000-7000-8000-00000000000a/00000000-0000-7000-8000-0000000d5702', 'p2.jpg', 'image/jpeg', 1000);
  INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes, checksum_sha256, available_at, deleted_at, delete_reason) VALUES
    ('00000000-0000-7000-8000-0000000d5703', '00000000-0000-7000-8000-00000000000a', 'PHOTO', 'DELETED', '00000000-0000-7000-8000-00000000000a/00000000-0000-7000-8000-0000000d5703', 'p3.jpg', 'image/jpeg', 1000, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef', now(), now(), 'test deleted');
  SET LOCAL session_replication_role = origin;
END $fn$;
GRANT EXECUTE ON FUNCTION tt.tr_fixture() TO PUBLIC;

-- ================================================================ TR-01 structure, RLS, privileges
SELECT tt.assert((SELECT count(*) FROM pg_class WHERE oid IN ('core.trainer_profiles'::regclass, 'core.specialties'::regclass, 'core.trainer_specialties'::regclass, 'core.trainer_certifications'::regclass)
                    AND relrowsecurity AND relforcerowsecurity AND relowner = 'app_migrator'::regrole) = 4, 'TR-01a the four tables have ROW LEVEL SECURITY enabled and FORCED, and the migration owner owns them');
SELECT tt.assert((SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('trainer_profiles','specialties','trainer_specialties','trainer_certifications') AND policyname = 'tenant_isolation') = 4
  AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('trainer_profiles','specialties','trainer_specialties','trainer_certifications')) = 4, 'TR-01b each table has exactly the tenant_isolation policy (no platform_admin policy)');
SELECT tt.assert(has_table_privilege('app_runtime', 'core.trainer_profiles', 'SELECT') AND has_table_privilege('app_runtime', 'core.trainer_profiles', 'INSERT')
  AND NOT has_table_privilege('app_runtime', 'core.trainer_profiles', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.trainer_profiles', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.trainer_profiles', 'status', 'UPDATE') AND has_column_privilege('app_runtime', 'core.trainer_profiles', 'bio_en', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.trainer_profiles', 'member_visible', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.trainer_profiles', 'employee_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.trainer_profiles', 'tenant_id', 'UPDATE'),
  'TR-01c the runtime reads and inserts profiles; it updates only the mutable columns; never the employee or the tenant; never deletes');
SELECT tt.assert(NOT has_column_privilege('app_runtime', 'core.specialties', 'code', 'UPDATE') AND has_column_privilege('app_runtime', 'core.specialties', 'name_en', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.trainer_specialties', 'profile_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.trainer_specialties', 'specialty_id', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.trainer_specialties', 'status', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.trainer_certifications', 'title', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.trainer_certifications', 'issued_on', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.trainer_certifications', 'profile_id', 'UPDATE') AND has_column_privilege('app_runtime', 'core.trainer_certifications', 'status', 'UPDATE')
  AND NOT has_table_privilege('app_runtime', 'core.specialties', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.trainer_specialties', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.trainer_certifications', 'DELETE'),
  'TR-01d the identity columns of specialties, links and certifications are not updatable by the runtime; no table can be deleted from');
SELECT tt.assert(NOT has_table_privilege('platform_admin', 'core.trainer_profiles', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.trainer_certifications', 'SELECT')
  AND NOT has_table_privilege('public', 'core.trainer_profiles', 'SELECT') AND NOT has_table_privilege('public', 'core.specialties', 'SELECT'), 'TR-01e the platform operator and PUBLIC have no access');
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core'
    AND p.proname IN ('trainer_lock_employee','trainer_check_file','trainer_profiles_guard','specialties_guard','trainer_specialties_guard','trainer_certifications_guard','employees_trainer_guard','trainer_audit_detail') AND p.prosecdef) = 0
  AND NOT has_function_privilege('app_runtime', 'core.trainer_profiles_guard()', 'EXECUTE') AND NOT has_function_privilege('app_runtime', 'core.trainer_certifications_guard()', 'EXECUTE'),
  'TR-01f the eight new functions are SECURITY INVOKER (the SECURITY DEFINER list of S05 is unchanged) and the guards are not callable');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'core' AND table_name IN ('trainer_profiles','specialties','trainer_specialties','trainer_certifications') AND column_name IN ('person_id','user_id','resource_id','branch_id','commission','health','medical')),
  'TR-01g no Person, User, resource, branch, commission or health column on any of the four tables (C8-1, C8-7, C8-8)');
SELECT tt.assert((SELECT count(*) FROM core.permissions WHERE code LIKE 'trainer%') = 0 AND (SELECT count(*) FROM core.permissions) = 13, 'TR-01h no permission code was added by this dose (C8-5): the catalogue still has its 13 codes');
SELECT tt.assert((SELECT count(*) FROM pg_trigger WHERE tgname IN ('trainer_profiles_no_delete','specialties_no_delete','trainer_specialties_no_delete','trainer_certifications_no_delete') AND NOT tgisinternal) = 4,
  'TR-01i each table has the append-only no-delete trigger');

-- ================================================================ TR-02 profile create and shape
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (%L, %L, %L, 'No Actor')$q$, :'T1', :'A', :'EM1'),
  '42501', 'TR-02a NEGATIVE: no verified actor, no profile (fail closed)');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_ar, display_name_en, bio_en) VALUES (:'T1', :'A', :'EM1', 'مدرب واحد', 'Trainer One', 'Strength coach');
SELECT tt.assert((SELECT status = 'ACTIVE' AND archived_at IS NULL AND NOT member_visible AND photo_file_id IS NULL FROM core.trainer_profiles WHERE id = :'T1'),
  'TR-02b POSITIVE: a profile is created ACTIVE, not visible to members (C8-9), with no photo');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en) VALUES (%L, %L, 'Second live')$q$, :'A', :'EM1'),
  '23505', 'TR-02c NEGATIVE: one profile that is not ARCHIVED per employee');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en) VALUES (%L, %L, 'Other tenant employee')$q$, :'A', :'EMB'),
  '23000', 'TR-02d NEGATIVE: the employee must belong to this tenant (guard and composite foreign key)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, status) VALUES (%L, %L, 'Born inactive', 'INACTIVE')$q$, :'A', :'EM2'),
  '23000', 'TR-02e NEGATIVE: a profile is created ACTIVE');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id) VALUES (%L, %L)$q$, :'A', :'EM2'),
  '23514', 'TR-02f NEGATIVE: a display name (Arabic or English) is required');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, bio_en) VALUES (%L, %L, 'Long bio', %L)$q$, :'A', :'EM2', repeat('x', 2001)),
  '23514', 'TR-02g NEGATIVE: a biography is at most 2000 characters (C8-9, provisional)');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en, bio_en) VALUES (:'T2', :'A', :'EM2', 'Trainer Two', repeat('x', 2000));
SELECT tt.assert((SELECT length(bio_en) = 2000 FROM core.trainer_profiles WHERE id = :'T2'), 'TR-02h POSITIVE: a biography of exactly 2000 characters is accepted');
SELECT tt.expect_sqlstate(format($q$UPDATE core.trainer_profiles SET employee_id = %L WHERE id = %L$q$, :'EM3', :'T2'), '42501', 'TR-02i NEGATIVE: the runtime cannot change the employee of a profile (column privilege)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.trainer_profiles SET tenant_id = %L WHERE id = %L$q$, :'B', :'T2'), '42501', 'TR-02j NEGATIVE: the runtime cannot change the tenant of a profile (column privilege)');
UPDATE core.trainer_profiles SET display_name_en = 'Trainer Two renamed', member_visible = true WHERE id = :'T2';
SELECT tt.assert((SELECT display_name_en = 'Trainer Two renamed' AND member_visible FROM core.trainer_profiles WHERE id = :'T2'), 'TR-02k POSITIVE: names, biographies and the visibility flag can be changed');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.trainer_profiles WHERE id = %L$q$, :'T2'), '42501', 'TR-02l NEGATIVE: the runtime cannot delete a profile');
ROLLBACK;
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
RESET ROLE;
SELECT tt.expect_error(format($q$DELETE FROM core.trainer_profiles WHERE id = %L$q$, :'T1'), 'TR-02m even a superuser cannot DELETE a profile (append-only trigger)');
ROLLBACK;
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
UPDATE core.employees SET status = 'ON_LEAVE' WHERE id = :'EM1';
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'On leave trainer');
SELECT tt.assert((SELECT count(*) FROM core.trainer_profiles WHERE id = :'T1') = 1, 'TR-02n POSITIVE: an employee ON_LEAVE can have a profile (C8-2: only TERMINATED is refused)');
ROLLBACK;
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = :'EM3';
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en) VALUES (%L, %L, 'Gone')$q$, :'A', :'EM3'),
  '23000', '%not TERMINATED%', 'TR-02o NEGATIVE: a TERMINATED employee cannot get a profile');
ROLLBACK;

-- ================================================================ TR-03 profile lifecycle
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
UPDATE core.trainer_profiles SET status = 'INACTIVE' WHERE id = :'T1';
SELECT tt.assert((SELECT status = 'INACTIVE' AND archived_at IS NULL FROM core.trainer_profiles WHERE id = :'T1'), 'TR-03a POSITIVE: ACTIVE to INACTIVE');
UPDATE core.trainer_profiles SET status = 'ACTIVE' WHERE id = :'T1';
SELECT tt.assert((SELECT status = 'ACTIVE' FROM core.trainer_profiles WHERE id = :'T1'), 'TR-03b POSITIVE: INACTIVE back to ACTIVE (employee not TERMINATED)');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T2', :'A', :'EM2', 'Trainer Two');
UPDATE core.trainer_profiles SET status = 'ARCHIVED' WHERE id = :'T2';
SELECT tt.assert((SELECT status = 'ARCHIVED' AND archived_at IS NOT NULL FROM core.trainer_profiles WHERE id = :'T2'), 'TR-03c POSITIVE: archiving sets archived_at by itself');
SELECT tt.expect_message(format($q$UPDATE core.trainer_profiles SET status = 'ACTIVE', archived_at = NULL WHERE id = %L$q$, :'T2'), '23000', '%archived trainer profile is final%', 'TR-03d NEGATIVE: an archived profile is final');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T3', :'A', :'EM2', 'Trainer Two again');
SELECT tt.assert((SELECT count(*) FROM core.trainer_profiles WHERE employee_id = :'EM2') = 2, 'TR-03e POSITIVE: after archiving, the same employee can get a new profile (the archived one stays as history)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.trainer_profiles SET status = 'DELETED' WHERE id = %L$q$, :'T3'), '23514', 'TR-03f NEGATIVE: an unknown status is refused');
ROLLBACK;
BEGIN; SELECT tt.tr_fixture();
SELECT core.set_tenant(:'A');
SET LOCAL session_replication_role = replica;
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en, status) VALUES (:'T1', :'A', :'EM1', 'Inactive trainer', 'INACTIVE');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = :'EM1';
SET LOCAL session_replication_role = origin;
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
SELECT tt.expect_message(format($q$UPDATE core.trainer_profiles SET status = 'ACTIVE' WHERE id = %L$q$, :'T1'), '23000', '%not TERMINATED%', 'TR-03g NEGATIVE: an INACTIVE profile of a TERMINATED employee cannot be reactivated');
UPDATE core.trainer_profiles SET status = 'ARCHIVED' WHERE id = :'T1';
SELECT tt.assert((SELECT status = 'ARCHIVED' FROM core.trainer_profiles WHERE id = :'T1'), 'TR-03h POSITIVE: that profile can still be archived');
ROLLBACK;

-- ================================================================ TR-04 employee termination guard (C8-2)
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
SELECT tt.expect_message(format($q$UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = %L$q$, :'EM1'),
  '23000', '%trainer profile that is not ARCHIVED%', 'TR-04a NEGATIVE: an employee with an ACTIVE profile cannot be terminated');
UPDATE core.trainer_profiles SET status = 'INACTIVE' WHERE id = :'T1';
SELECT tt.expect_message(format($q$UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = %L$q$, :'EM1'),
  '23000', '%trainer profile that is not ARCHIVED%', 'TR-04b NEGATIVE: an INACTIVE profile also blocks the termination');
UPDATE core.employees SET status = 'ON_LEAVE' WHERE id = :'EM1';
SELECT tt.assert((SELECT status = 'ON_LEAVE' FROM core.employees WHERE id = :'EM1'), 'TR-04c POSITIVE: ON_LEAVE is not blocked by the profile');
UPDATE core.trainer_profiles SET status = 'ARCHIVED' WHERE id = :'T1';
UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = :'EM1';
SELECT tt.assert((SELECT status = 'TERMINATED' FROM core.employees WHERE id = :'EM1') AND (SELECT status = 'ARCHIVED' FROM core.trainer_profiles WHERE id = :'T1'),
  'TR-04d POSITIVE: after the profile is ARCHIVED the employee can be terminated; the profile row stays (no cascade)');
UPDATE core.employees SET status = 'TERMINATED', terminated_on = DATE '2026-06-01', termination_reason = 'resigned' WHERE id = :'EM2';
SELECT tt.assert((SELECT status = 'TERMINATED' FROM core.employees WHERE id = :'EM2'), 'TR-04e POSITIVE: an employee with no profile is terminated as before');
ROLLBACK;

-- ================================================================ TR-05 specialties and links
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.specialties (tenant_id, code, name_en) VALUES (%L, 'YOGA', 'Yoga')$q$, :'A'), '42501', 'TR-05a NEGATIVE: no verified actor, no specialty (fail closed)');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.specialties (id, tenant_id, code, name_ar, name_en) VALUES (:'S1', :'A', 'YOGA', 'يوغا', 'Yoga');
INSERT INTO core.specialties (id, tenant_id, code, name_en) VALUES (:'S2', :'A', 'BOXING', 'Boxing');
SELECT tt.assert((SELECT count(*) FROM core.specialties) = 2 AND (SELECT status = 'ACTIVE' FROM core.specialties WHERE id = :'S1'), 'TR-05b POSITIVE: specialties are created ACTIVE (no platform seed: the catalogue was empty before)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.specialties (tenant_id, code, name_en) VALUES (%L, 'YOGA', 'Yoga again')$q$, :'A'), '23505', 'TR-05c NEGATIVE: a specialty code is unique within the tenant');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.specialties (tenant_id, code, name_en) VALUES (%L, 'bad code', 'x')$q$, :'A'), '23514', 'TR-05d NEGATIVE: the code format is enforced');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.specialties (tenant_id, code) VALUES (%L, 'NONAME')$q$, :'A'), '23514', 'TR-05e NEGATIVE: a name is required');
SELECT tt.expect_sqlstate(format($q$UPDATE core.specialties SET code = 'NEW' WHERE id = %L$q$, :'S1'), '42501', 'TR-05f NEGATIVE: the runtime cannot change the code of a specialty (column privilege)');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
INSERT INTO core.trainer_specialties (id, tenant_id, profile_id, specialty_id) VALUES (:'L1', :'A', :'T1', :'S1');
SELECT tt.assert((SELECT status = 'ACTIVE' AND removed_at IS NULL FROM core.trainer_specialties WHERE id = :'L1'), 'TR-05g POSITIVE: a specialty is linked to a profile');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES (%L, %L, %L)$q$, :'A', :'T1', :'S1'), '23505', 'TR-05h NEGATIVE: the same specialty is linked once among ACTIVE links');
UPDATE core.trainer_specialties SET status = 'REMOVED' WHERE id = :'L1';
SELECT tt.assert((SELECT status = 'REMOVED' AND removed_at IS NOT NULL FROM core.trainer_specialties WHERE id = :'L1'), 'TR-05i POSITIVE: removing a link sets removed_at by itself');
INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES (:'A', :'T1', :'S1');
SELECT tt.assert((SELECT count(*) FROM core.trainer_specialties WHERE profile_id = :'T1' AND specialty_id = :'S1') = 2, 'TR-05j POSITIVE: after removal the specialty can be added again (the removed row stays as history)');
SELECT tt.expect_message(format($q$UPDATE core.trainer_specialties SET status = 'ACTIVE', removed_at = NULL WHERE id = %L$q$, :'L1'), '23000', '%removed specialty link is final%', 'TR-05k NEGATIVE: a removed link is final');
UPDATE core.specialties SET status = 'ARCHIVED' WHERE id = :'S2';
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES (%L, %L, %L)$q$, :'A', :'T1', :'S2'), '23000', '%ACTIVE specialty%', 'TR-05l NEGATIVE: an ARCHIVED specialty cannot be linked');
SELECT tt.expect_message(format($q$UPDATE core.specialties SET status = 'ACTIVE', archived_at = NULL WHERE id = %L$q$, :'S2'), '23000', '%archived specialty is final%', 'TR-05m NEGATIVE: an archived specialty is final');
UPDATE core.trainer_profiles SET status = 'ARCHIVED' WHERE id = :'T1';
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES (%L, %L, %L)$q$, :'A', :'T1', :'S1'), '23000', '%not ARCHIVED%', 'TR-05n NEGATIVE: an ARCHIVED profile takes no new specialty');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.specialties WHERE id = %L$q$, :'S1'), '42501', 'TR-05o NEGATIVE: the runtime cannot delete a specialty');
ROLLBACK;

-- ================================================================ TR-06 certifications and verification
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, certificate_no, issued_on, expires_on) VALUES (:'C1', :'A', :'T1', 'Level 3 PT', 'REPs', 'N-77', DATE '2025-01-10', DATE '2028-01-10');
SELECT tt.assert((SELECT status = 'UNVERIFIED' AND verified_at IS NULL AND verified_by_actor IS NULL AND revoked_at IS NULL FROM core.trainer_certifications WHERE id = :'C1'), 'TR-06a POSITIVE: a certification is created UNVERIFIED with no verifier');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, status, verified_at, verified_by_actor) VALUES (%L, %L, 'x', 'y', DATE '2025-01-10', 'VERIFIED', now(), %L)$q$, :'A', :'T1', :'OWN1'),
  '23000', 'TR-06b NEGATIVE: a certification cannot be born VERIFIED (nobody verified it)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, expires_on) VALUES (%L, %L, 'x', 'y', DATE '2025-01-10', DATE '2024-01-10')$q$, :'A', :'T1'),
  '23514', 'TR-06c NEGATIVE: the expiry cannot be before the issue date');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on) VALUES (%L, %L, '   ', 'y', DATE '2025-01-10')$q$, :'A', :'T1'),
  '23514', 'TR-06d NEGATIVE: a title is required');
SELECT tt.expect_sqlstate(format($q$UPDATE core.trainer_certifications SET title = 'Other' WHERE id = %L$q$, :'C1'), '42501', 'TR-06e NEGATIVE: the runtime cannot change the title (column privilege)');
UPDATE core.trainer_certifications SET expires_on = DATE '2029-01-10' WHERE id = :'C1';
SELECT tt.assert((SELECT expires_on = DATE '2029-01-10' FROM core.trainer_certifications WHERE id = :'C1'), 'TR-06f POSITIVE: the expiry date of a certification can be extended (renewal)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.trainer_certifications SET verified_at = now(), verified_by_actor = %L WHERE id = %L$q$, :'MGR', :'C1'),
  '23000', 'TR-06g NEGATIVE: verification fields cannot be set without going UNVERIFIED to VERIFIED');
UPDATE core.trainer_certifications SET status = 'VERIFIED', verified_at = now() - interval '5 years', verified_by_actor = :'MGR' WHERE id = :'C1';
SELECT tt.assert((SELECT status = 'VERIFIED' AND verified_by_actor = :'OWN1' AND verified_at > now() - interval '1 minute' FROM core.trainer_certifications WHERE id = :'C1'),
  'TR-06h POSITIVE: the verifier and the time come from the verified actor and the transaction; the values the caller supplied (another user, five years ago) are overwritten, never trusted');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET status = 'UNVERIFIED', verified_at = NULL, verified_by_actor = NULL WHERE id = %L$q$, :'C1'), '23000', '%cannot go back to UNVERIFIED%', 'TR-06i NEGATIVE: a verified certification cannot go back to UNVERIFIED');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET verified_by_actor = %L WHERE id = %L$q$, :'MGR', :'C1'), '23000', '%already verified%', 'TR-06j NEGATIVE: the verifier of a verified certification cannot be replaced');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET status = 'REVOKED', revoked_at = now() WHERE id = %L$q$, :'C1'), '23514', '%trainer_certifications_revoked_check%', 'TR-06k NEGATIVE: a revocation needs a reason (CHECK)');
UPDATE core.trainer_certifications SET status = 'REVOKED', revoked_reason = 'issuer withdrew the certificate' WHERE id = :'C1';
SELECT tt.assert((SELECT status = 'REVOKED' AND revoked_at IS NOT NULL AND verified_by_actor = :'OWN1' FROM core.trainer_certifications WHERE id = :'C1'), 'TR-06l POSITIVE: a verified certification can be revoked with a reason; revoked_at is set by itself and the earlier verifier is kept');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET expires_on = DATE '2030-01-01' WHERE id = %L$q$, :'C1'), '23000', '%revoked certification is final%', 'TR-06m NEGATIVE: a revoked certification is final');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, issued_on) VALUES (:'C2', :'A', :'T1', 'First aid', 'Red Crescent', DATE '2024-05-01');
UPDATE core.trainer_certifications SET status = 'REVOKED', revoked_reason = 'entered by mistake' WHERE id = :'C2';
SELECT tt.assert((SELECT status = 'REVOKED' AND verified_at IS NULL AND verified_by_actor IS NULL FROM core.trainer_certifications WHERE id = :'C2'), 'TR-06n POSITIVE: an UNVERIFIED certification can be revoked directly');
SELECT tt.assert((SELECT count(*) FROM core.trainer_certifications WHERE expires_on IS NULL) = 1, 'TR-06o POSITIVE: a certification with no expiry is allowed; expiry is derived by the reader (no time-driven status exists)');
ROLLBACK;
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, issued_on) VALUES (:'C1', :'A', :'T1', 'Level 3 PT', 'REPs', DATE '2025-01-10');
UPDATE core.trainer_profiles SET status = 'ARCHIVED' WHERE id = :'T1';
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on) VALUES (%L, %L, 'x', 'y', DATE '2025-01-10')$q$, :'A', :'T1'), '23000', '%ARCHIVED trainer profile%', 'TR-06p NEGATIVE: an ARCHIVED profile takes no new certification');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET status = 'VERIFIED' WHERE id = %L$q$, :'C1'), '23000', '%ARCHIVED trainer profile cannot be changed%', 'TR-06q NEGATIVE: a certification of an ARCHIVED profile cannot be verified');
UPDATE core.trainer_certifications SET status = 'REVOKED', revoked_reason = 'profile archived' WHERE id = :'C1';
SELECT tt.assert((SELECT status = 'REVOKED' FROM core.trainer_certifications WHERE id = :'C1'), 'TR-06r POSITIVE: a certification of an ARCHIVED profile can still be revoked');
ROLLBACK;

-- ================================================================ TR-07 files (photo C8-6, evidence C8-4)
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en, photo_file_id) VALUES (:'T1', :'A', :'EM1', 'With photo', :'FP1');
SELECT tt.assert((SELECT photo_file_id = :'FP1' FROM core.trainer_profiles WHERE id = :'T1'), 'TR-07a POSITIVE: a profile links an AVAILABLE PHOTO file of its tenant');
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, photo_file_id) VALUES (%L, %L, 'x', %L)$q$, :'A', :'EM2', :'FP2'), '23000', '%AVAILABLE PHOTO file%', 'TR-07b NEGATIVE: a PENDING photo cannot be linked');
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, photo_file_id) VALUES (%L, %L, 'x', %L)$q$, :'A', :'EM2', :'FP3'), '23000', '%AVAILABLE PHOTO file%', 'TR-07c NEGATIVE: a DELETED photo cannot be linked');
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, photo_file_id) VALUES (%L, %L, 'x', %L)$q$, :'A', :'EM2', :'FD1'), '23000', '%AVAILABLE PHOTO file%', 'TR-07d NEGATIVE: a DOCUMENT file cannot be the photo');
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, photo_file_id) VALUES (%L, %L, 'x', %L)$q$, :'A', :'EM2', :'FPB'), '23000', '%AVAILABLE PHOTO file%', 'TR-07e NEGATIVE: a photo of another tenant is invisible, so it cannot be linked');
UPDATE core.trainer_profiles SET photo_file_id = NULL WHERE id = :'T1';
SELECT tt.assert((SELECT photo_file_id IS NULL FROM core.trainer_profiles WHERE id = :'T1'), 'TR-07f POSITIVE: the photo link can be removed');
SELECT tt.expect_message(format($q$UPDATE core.trainer_profiles SET photo_file_id = %L WHERE id = %L$q$, :'FP3', :'T1'), '23000', '%AVAILABLE PHOTO file%', 'TR-07g NEGATIVE: changing the photo to a DELETED file is refused');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, issued_on, evidence_file_id) VALUES (:'C1', :'A', :'T1', 'With evidence', 'REPs', DATE '2025-01-10', :'FD1');
SELECT tt.assert((SELECT evidence_file_id = :'FD1' FROM core.trainer_certifications WHERE id = :'C1'), 'TR-07h POSITIVE: a certification links an AVAILABLE DOCUMENT file as evidence');
SELECT tt.expect_message(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, evidence_file_id) VALUES (%L, %L, 'x', 'y', DATE '2025-01-10', %L)$q$, :'A', :'T1', :'FP1'), '23000', '%AVAILABLE DOCUMENT file%', 'TR-07i NEGATIVE: a PHOTO cannot be evidence');
SELECT tt.expect_message(format($q$UPDATE core.trainer_certifications SET evidence_file_id = %L WHERE id = %L$q$, :'FPB', :'C1'), '23000', '%AVAILABLE DOCUMENT file%', 'TR-07j NEGATIVE: evidence of another tenant cannot be linked');
UPDATE core.trainer_certifications SET evidence_file_id = :'FD2' WHERE id = :'C1';
SELECT tt.assert((SELECT evidence_file_id = :'FD2' FROM core.trainer_certifications WHERE id = :'C1'), 'TR-07k POSITIVE: the evidence can be replaced by another AVAILABLE document');
ROLLBACK;

-- ================================================================ TR-08 tenant isolation
BEGIN; SELECT tt.tr_fixture();
SELECT core.set_tenant(:'A');
SET LOCAL ROLE app_runtime; SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer A');
INSERT INTO core.specialties (id, tenant_id, code, name_en) VALUES (:'S1', :'A', 'YOGA', 'Yoga');
INSERT INTO core.trainer_specialties (id, tenant_id, profile_id, specialty_id) VALUES (:'L1', :'A', :'T1', :'S1');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, issued_on) VALUES (:'C1', :'A', :'T1', 'Cert A', 'X', DATE '2025-01-10');
SELECT core.set_tenant(:'B'); SELECT tt.as_actor(:'OWNB');
SELECT tt.assert((SELECT count(*) FROM core.trainer_profiles) = 0 AND (SELECT count(*) FROM core.specialties) = 0 AND (SELECT count(*) FROM core.trainer_specialties) = 0 AND (SELECT count(*) FROM core.trainer_certifications) = 0,
  'TR-08a tenant B sees none of the four tables of tenant A');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'TB', :'B', :'EMB', 'Trainer B');
INSERT INTO core.specialties (id, tenant_id, code, name_en) VALUES (:'SB', :'B', 'YOGA', 'Yoga B');
SELECT tt.assert((SELECT count(*) FROM core.trainer_profiles) = 1 AND (SELECT count(*) FROM core.specialties) = 1, 'TR-08b POSITIVE: tenant B has its own profile and a specialty with the same code (the code is unique per tenant)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_specialties (tenant_id, profile_id, specialty_id) VALUES (%L, %L, %L)$q$, :'B', :'TB', :'S1'), '23000', 'TR-08c NEGATIVE: a link cannot point at a specialty of another tenant');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on) VALUES (%L, %L, 'x', 'y', DATE '2025-01-10')$q$, :'B', :'T1'), '23000', 'TR-08d NEGATIVE: a certification cannot point at a profile of another tenant');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en) VALUES (%L, %L, 'cross')$q$, :'A', :'EM2'), '42501', 'TR-08e NEGATIVE: a row for tenant A cannot be written while the context is tenant B');
SELECT tt.assert((SELECT count(*) FROM core.trainer_profiles WHERE id = :'T1') = 0 AND (SELECT count(*) FROM core.trainer_certifications WHERE id = :'C1') = 0, 'TR-08f tenant B cannot read a profile or a certification of tenant A by id');
ROLLBACK;

-- ================================================================ TR-09 audit (F-5): the security row by core.person_operation_audit(), the ordinary row by core.trainer_audit_detail()
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en, bio_en) VALUES (:'T1', :'A', :'EM1', 'Secret Name', 'Secret biography');
UPDATE core.trainer_profiles SET status = 'INACTIVE' WHERE id = :'T1';
INSERT INTO core.specialties (id, tenant_id, code, name_en) VALUES (:'S1', :'A', 'YOGA', 'Yoga');
INSERT INTO core.trainer_specialties (id, tenant_id, profile_id, specialty_id) VALUES (:'L1', :'A', :'T1', :'S1');
INSERT INTO core.trainer_certifications (id, tenant_id, profile_id, title, issuer, certificate_no, issued_on) VALUES (:'C1', :'A', :'T1', 'Level 3 PT', 'REPs', 'SECRET-NO-1', DATE '2025-01-10');
UPDATE core.trainer_certifications SET status = 'VERIFIED' WHERE id = :'C1';
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'T1' AND action = 'security.trainer_profile.created' AND actor_id = :'OWN1') = 1
  AND (SELECT count(*) FROM core.audit_log WHERE resource_id = :'T1' AND action = 'security.trainer_profile.inactive' AND actor_id = :'OWN1') = 1,
  'TR-09a the security rows of a profile (created, inactive) carry the verified actor');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'T1' AND action = 'trainer_profile.create' AND details ->> 'employee_id' = :'EM1') = 1
  AND (SELECT count(*) FROM core.audit_log WHERE resource_id = :'T1' AND action = 'trainer_profile.status_change' AND details ->> 'from_status' = 'ACTIVE' AND details ->> 'to_status' = 'INACTIVE') = 1,
  'TR-09b the ordinary rows carry the employee and the status change');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'S1' AND action = 'security.specialty.created') = 1 AND (SELECT count(*) FROM core.audit_log WHERE resource_id = :'L1' AND action = 'security.trainer_specialty.created') = 1,
  'TR-09c specialties and links are audited');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'C1' AND action = 'security.trainer_certification.verified' AND actor_id = :'OWN1') = 1
  AND (SELECT details ->> 'verified_by_actor' = :'OWN1' FROM core.audit_log WHERE resource_id = :'C1' AND action = 'trainer_certification.status_change'),
  'TR-09d a verification is audited with the actor and the verifier');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.audit_log WHERE resource_id IN (:'T1', :'S1', :'L1', :'C1') AND (details::text LIKE '%Secret%' OR details::text LIKE '%SECRET-NO%' OR details::text LIKE '%Level 3%')),
  'TR-09e no audit row carries a name, a biography, a title or a certificate number (no personal text in the audit)');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'T1' AND actor_id IS NULL) = 0, 'TR-09f every audit row of the profile has an actor');
ROLLBACK;

-- ================================================================ TR-10 person registry (D-4): an employee record with a trainer profile still blocks a merge
BEGIN; SELECT tt.tr_fixture(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'Trainer One');
SELECT tt.assert(core.person_merge_blockers(:'A', :'P1') = ARRAY['core.employees']::text[], 'TR-10a the person of an employee with a trainer profile is reported as blocked by core.employees (D-4 stands)');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.person_relationship_registry WHERE ref_table IN ('trainer_profiles','specialties','trainer_specialties','trainer_certifications')),
  'TR-10b the four tables are not in the person registry: none of them has a person_id column, so there is no soft reference to classify');
ROLLBACK;

-- ================================================================ TR-11 CHECK constraints stand alone (guards off)
BEGIN; SELECT tt.tr_fixture();
SET LOCAL session_replication_role = replica;
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, status) VALUES (%L, %L, 'x', 'BOGUS')$q$, :'A', :'EM1'), '23514', 'TR-11a the profile status CHECK stands without the guard');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, status) VALUES (%L, %L, 'x', 'ARCHIVED')$q$, :'A', :'EM1'), '23514', 'TR-11b ARCHIVED without archived_at is refused by CHECK');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_profiles (tenant_id, employee_id, display_name_en, archived_at) VALUES (%L, %L, 'x', now())$q$, :'A', :'EM1'), '23514', 'TR-11c archived_at on a non-ARCHIVED profile is refused by CHECK');
INSERT INTO core.trainer_profiles (id, tenant_id, employee_id, display_name_en) VALUES (:'T1', :'A', :'EM1', 'x');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, status) VALUES (%L, %L, 't', 'i', DATE '2025-01-10', 'VERIFIED')$q$, :'A', :'T1'), '23514', 'TR-11d VERIFIED without verified_at is refused by CHECK');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, verified_at) VALUES (%L, %L, 't', 'i', DATE '2025-01-10', now())$q$, :'A', :'T1'), '23514', 'TR-11e a verification time with no verifier is refused by CHECK');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on, status) VALUES (%L, %L, 't', 'i', DATE '2025-01-10', 'REVOKED')$q$, :'A', :'T1'), '23514', 'TR-11f REVOKED without time and reason is refused by CHECK');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.trainer_certifications (tenant_id, profile_id, title, issuer, issued_on) VALUES (%L, %L, 't', 'i', DATE '1900-01-01')$q$, :'A', :'T1'), '23514', 'TR-11g an implausible issue date is refused by CHECK');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.specialties (tenant_id, code, name_en, status) VALUES (%L, 'X1', 'x', 'ARCHIVED')$q$, :'A'), '23514', 'TR-11h ARCHIVED specialty without archived_at is refused by CHECK');
ROLLBACK;
