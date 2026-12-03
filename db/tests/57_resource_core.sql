-- 57_resource_core.sql: Phase 1C dose 1C-6 (owner authorisation of 2026-12-03, D-6 still open): Resource core (D24). Migration 0022.
-- Ids RC-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4) and by db/ci/required-test-ids.expected.
--   RC-01 structure, RLS, privileges, catalogue   RC-02 resources (shape, parent, immutability)   RC-03 holds (overlap, ancestors, status rules)
--   RC-04 release (guarded UPDATE, permission in the branch)   RC-05 tenant isolation   RC-06 audit (F-5)   RC-07 CHECK constraints stand alone (guards off)
-- Real rows, real triggers, real roles (app_runtime, platform_admin). Every block rolls back; nothing committed is left behind.
-- Single session on purpose: the races (two sessions, both orderings) are in 58_resource_overlap_concurrency.sh.
-- Assumptions (stated): READ COMMITTED; now() is the transaction start, so holds use fixed ranges in 2090 (future) and 2020 (past), never near now().
-- The verified actor here comes from the test key of 00_setup.sql (core.assume_actor); it proves the database path only. The production issuer does not exist.
-- Uses the committed fixtures of 48_authorization.sql (users OWN1, MGR, OWNB) and the tenants A and B; no existing fixture is changed.
\set ON_ERROR_STOP on
\set A  '00000000-0000-7000-8000-00000000000a'
\set B  '00000000-0000-7000-8000-00000000000b'
\set A1 '00000000-0000-7000-8000-0000000000a1'
\set A2 '00000000-0000-7000-8000-0000000000a2'
\set B1 '00000000-0000-7000-8000-0000000000b1'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set MGR  '00000000-0000-7000-8000-0000000f0a03'
\set OWNB '00000000-0000-7000-8000-0000000f0b01'
\set R1 '00000000-0000-7000-8000-0000000d1001'
\set R2 '00000000-0000-7000-8000-0000000d1002'
\set R3 '00000000-0000-7000-8000-0000000d1003'
\set R4 '00000000-0000-7000-8000-0000000d1004'
\set R5 '00000000-0000-7000-8000-0000000d1005'
\set R6 '00000000-0000-7000-8000-0000000d1006'
\set RA2 '00000000-0000-7000-8000-0000000d1a02'
\set RB '00000000-0000-7000-8000-0000000d1b01'
\set H1 '00000000-0000-7000-8000-0000000d2001'
\set H2 '00000000-0000-7000-8000-0000000d2002'
\set H3 '00000000-0000-7000-8000-0000000d2003'
\set HA2 '00000000-0000-7000-8000-0000000d2a02'
\set HB '00000000-0000-7000-8000-0000000d2b01'
\set ROLE '00000000-0000-7000-8000-0000000d3001'
\set ASG  '00000000-0000-7000-8000-0000000d3002'
\set ROLEB '00000000-0000-7000-8000-0000000d3003'
\set ASGB  '00000000-0000-7000-8000-0000000d3004'

-- A role that holds resource.hold.release, assigned to MGR for branch A1 ONLY. Created as superuser inside the calling transaction (guards off for the
-- fixture rows); nothing outside the transaction. The six system roles hold the code nowhere (RC-01h).
CREATE OR REPLACE FUNCTION tt.rc_grant() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO core.roles (id, tenant_id, kind, name_en) VALUES ('00000000-0000-7000-8000-0000000d3001', '00000000-0000-7000-8000-00000000000a', 'CUSTOM', 'RC hold releaser');
  INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d3001', 'resource.hold.release');
  INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at)
    VALUES ('00000000-0000-7000-8000-0000000d3002', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000f0a03', '00000000-0000-7000-8000-0000000d3001',
            'BRANCHES', 'ACTIVE', '00000000-0000-7000-8000-0000000f0a01', '00000000-0000-7000-8000-0000000f0a01', now());
  INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id)
    VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d3002', '00000000-0000-7000-8000-0000000000a1');
  SET LOCAL session_replication_role = origin;
END $fn$;
GRANT EXECUTE ON FUNCTION tt.rc_grant() TO PUBLIC;

-- The same for tenant B (closure patch, RC-09): OWNB holds resource.hold.release for branch B1, so a refusal in RC-09 is the tenant boundary and not a missing permission.
CREATE OR REPLACE FUNCTION tt.rc_grant_b() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  SET LOCAL session_replication_role = replica;
  -- tenant B's ceiling holds only branch.read and role.read (48_authorization.sql); has_permission needs the code in the ceiling as well as in the role
  INSERT INTO core.tenant_permissions (tenant_id, permission_code) VALUES ('00000000-0000-7000-8000-00000000000b', 'resource.hold.release');
  INSERT INTO core.roles (id, tenant_id, kind, name_en) VALUES ('00000000-0000-7000-8000-0000000d3003', '00000000-0000-7000-8000-00000000000b', 'CUSTOM', 'RC hold releaser B');
  INSERT INTO core.role_permissions (tenant_id, role_id, permission_code) VALUES ('00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d3003', 'resource.hold.release');
  INSERT INTO core.role_assignments (id, tenant_id, user_id, role_id, scope_kind, status, assigned_by, decided_by, decided_at)
    VALUES ('00000000-0000-7000-8000-0000000d3004', '00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000f0b01', '00000000-0000-7000-8000-0000000d3003',
            'BRANCHES', 'ACTIVE', '00000000-0000-7000-8000-0000000f0b01', '00000000-0000-7000-8000-0000000f0b01', now());
  INSERT INTO core.role_assignment_branches (tenant_id, assignment_id, branch_id)
    VALUES ('00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d3004', '00000000-0000-7000-8000-0000000000b1');
  SET LOCAL session_replication_role = origin;
END $fn$;
GRANT EXECUTE ON FUNCTION tt.rc_grant_b() TO PUBLIC;

-- ================================================================ RC-01 structure, RLS, privileges, catalogue
SELECT tt.assert((SELECT count(*) FROM pg_class WHERE oid IN ('core.resources'::regclass, 'core.resource_holds'::regclass) AND relrowsecurity AND relforcerowsecurity AND relowner = 'app_migrator'::regrole) = 2,
  'RC-01a both tables have ROW LEVEL SECURITY enabled and FORCED, and the migration owner owns them');
SELECT tt.assert((SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('resources','resource_holds') AND policyname = 'tenant_isolation') = 2
  AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('resources','resource_holds')) = 2, 'RC-01b each table has exactly the tenant_isolation policy (no platform_admin policy)');
SELECT tt.assert(has_table_privilege('app_runtime', 'core.resources', 'SELECT') AND has_table_privilege('app_runtime', 'core.resources', 'INSERT')
  AND NOT has_table_privilege('app_runtime', 'core.resources', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.resources', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.resources', 'status', 'UPDATE') AND has_column_privilege('app_runtime', 'core.resources', 'name_en', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.resources', 'code', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.resources', 'parent_id', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.resources', 'branch_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.resources', 'tenant_id', 'UPDATE'),
  'RC-01c the runtime reads and inserts resources; it updates only names and status; it never deletes');
SELECT tt.assert(has_table_privilege('app_runtime', 'core.resource_holds', 'SELECT') AND has_table_privilege('app_runtime', 'core.resource_holds', 'INSERT')
  AND NOT has_table_privilege('app_runtime', 'core.resource_holds', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.resource_holds', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.resource_holds', 'status', 'UPDATE') AND has_column_privilege('app_runtime', 'core.resource_holds', 'release_reason', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.resource_holds', 'starts_at', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.resource_holds', 'ends_at', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.resource_holds', 'resource_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.resource_holds', 'tenant_id', 'UPDATE'),
  'RC-01d the runtime updates only the release columns of a hold; never time, resource or tenant; never deletes');
SELECT tt.assert(NOT has_table_privilege('platform_admin', 'core.resources', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.resource_holds', 'SELECT')
  AND NOT has_table_privilege('public', 'core.resources', 'SELECT') AND NOT has_table_privilege('public', 'core.resource_holds', 'SELECT'), 'RC-01e the platform operator and PUBLIC have no access');
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core'
    AND p.proname IN ('resources_guard','resource_holds_guard','resource_audit_detail','resource_require_actor','resource_chain') AND p.prosecdef) = 0
  AND NOT has_function_privilege('app_runtime', 'core.resources_guard()', 'EXECUTE') AND NOT has_function_privilege('app_runtime', 'core.resource_holds_guard()', 'EXECUTE'),
  'RC-01f the five new functions are SECURITY INVOKER (the SECURITY DEFINER list of S05 is unchanged) and the guards are not callable');
SELECT tt.assert((SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'resource_holds_no_overlap' AND contype = 'x')
  = 'EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, ''[)''::text) WITH &&) WHERE ((status = ''ACTIVE''::text))', 'RC-01g the exclusion constraint has exactly the planned definition');
SELECT tt.assert((SELECT count(*) FROM core.role_permissions rp JOIN core.roles r ON r.tenant_id = rp.tenant_id AND r.id = rp.role_id WHERE rp.permission_code = 'resource.hold.release' AND r.kind = 'SYSTEM') = 0
  AND (SELECT count(*) FROM core.permissions WHERE code = 'resource.hold.release' AND NOT sensitive) = 1, 'RC-01h the catalogue has resource.hold.release and no system role holds it');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'core' AND table_name = 'resources' AND column_name = 'capacity')
  AND NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'core' AND table_name IN ('resources','resource_holds') AND column_name IN ('person_id','user_id','created_by','owner_id')),
  'RC-01i no capacity column (17a) and no Person, User or owner column on either table');
SELECT tt.assert((SELECT n.nspname FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace WHERE e.extname = 'btree_gist') = 'public', 'RC-01j btree_gist is installed in schema public');
SELECT tt.expect_sqlstate($q$INSERT INTO core.permissions (code, description) VALUES ('Bad Code', 'x')$q$, '23514', 'RC-01k NEGATIVE: the permission-code format still rejects a malformed code');
SELECT tt.expect_sqlstate($q$INSERT INTO core.permissions (code, description) VALUES ('a.b.c.d', 'x')$q$, '23514', 'RC-01l NEGATIVE: the permission-code format allows at most three segments');

-- ================================================================ RC-02 resources
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, %L, 'ROOM', 'NOACTOR', 'x')$q$, :'R1', :'A', :'A1'),
  '42501', 'RC-02a NEGATIVE: no verified actor, no resource (fail closed)');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'POOL', 'POOL1', 'Main pool');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_ar) VALUES (:'R2', :'A', :'A1', :'R1', 'ZONE', 'LANE1', 'ممر 1');
SELECT tt.assert((SELECT status = 'ACTIVE' AND archived_at IS NULL FROM core.resources WHERE id = :'R1') AND (SELECT parent_id = :'R1' FROM core.resources WHERE id = :'R2'),
  'RC-02b POSITIVE: a resource and a child resource are created ACTIVE');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'LOCKER', 'LK1', 'x')$q$, :'A', :'A1'),
  '23514', 'RC-02c NEGATIVE: LOCKER is not a resource type (M-14)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'ROOM', 'lower', 'x')$q$, :'A', :'A1'),
  '23514', 'RC-02d NEGATIVE: the code format is enforced');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'ROOM', 'POOL1', 'dup')$q$, :'A', :'A1'),
  '23505', 'RC-02e NEGATIVE: a code is unique within its branch');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'RA2', :'A', :'A2', 'POOL', 'POOL1', 'Annex pool');
SELECT tt.assert((SELECT count(*) FROM core.resources WHERE code = 'POOL1') = 2, 'RC-02f POSITIVE: the same code may exist in another branch');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (%L, %L, %L, 'ZONE', 'XB', 'x')$q$, :'A', :'A2', :'R1'),
  '23000', 'RC-02g NEGATIVE: a child belongs to the same branch as its parent');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'ROOM', 'XT', 'x')$q$, :'A', :'B1'),
  '23000', 'RC-02h NEGATIVE: the branch must be an ACTIVE branch of this tenant (guard; the composite foreign key stands behind it)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'ROOM', 'NONAME', NULL)$q$, :'A', :'A1'),
  '23514', 'RC-02i NEGATIVE: a name (Arabic or English) is required');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en, status, archived_at) VALUES (%L, %L, 'ROOM', 'ARCH', 'x', 'ARCHIVED', now())$q$, :'A', :'A1'),
  '23000', 'RC-02j NEGATIVE: a resource is created ACTIVE');
-- immutability (the runtime has no column privilege; the guard stands behind it for any role that has one)
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET code = 'NEWCODE' WHERE id = %L$q$, :'R2'), '42501', 'RC-02k NEGATIVE: the runtime cannot update the code (column privilege)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET parent_id = NULL WHERE id = %L$q$, :'R2'), '42501', 'RC-02l NEGATIVE: the runtime cannot re-parent a resource (column privilege)');
-- depth is not capped
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES
  (:'R3', :'A', :'A1', :'R2', 'ZONE', 'D3', 'd3');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES
  (:'R4', :'A', :'A1', :'R3', 'ZONE', 'D4', 'd4');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES
  (:'R5', :'A', :'A1', :'R4', 'ZONE', 'D5', 'd5');
SELECT tt.assert((SELECT array_length(core.resource_chain(:'A', :'R5'), 1)) = 5, 'RC-02m POSITIVE: a five-level hierarchy is accepted (no depth cap) and the chain lists every ancestor');
-- status rules
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R5';
UPDATE core.resources SET status = 'ACTIVE' WHERE id = :'R5';
UPDATE core.resources SET status = 'ARCHIVED' WHERE id = :'R5';
SELECT tt.assert((SELECT status = 'ARCHIVED' AND archived_at IS NOT NULL FROM core.resources WHERE id = :'R5'), 'RC-02n POSITIVE: ACTIVE -> INACTIVE -> ACTIVE -> ARCHIVED; the database sets archived_at');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'ACTIVE', archived_at = NULL WHERE id = %L$q$, :'R5'), '23000', 'RC-02o NEGATIVE: an archived resource is final');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (%L, %L, %L, 'ZONE', 'UNDERARCH', 'x')$q$, :'A', :'A1', :'R5'),
  '23000', 'RC-02p NEGATIVE: an archived resource takes no new child');
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R3';
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (%L, %L, %L, 'ZONE', 'UNDERINACT', 'x')$q$, :'A', :'A1', :'R3'),
  '23000', 'RC-02q NEGATIVE: an INACTIVE resource takes no new child');
ROLLBACK;

-- ================================================================ RC-03 holds
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'POOL', 'POOL1', 'Main pool');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R2', :'A', :'A1', :'R1', 'ZONE', 'MID', 'Middle');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R3', :'A', :'A1', :'R2', 'ZONE', 'LEAF', 'Leaf');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R4', :'A', :'A1', 'COURT', 'COURT1', 'Court');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R4', '2090-01-01 10:00+00', '2090-01-01 11:00+00');
SELECT tt.assert((SELECT status = 'ACTIVE' AND released_at IS NULL AND release_reason IS NULL FROM core.resource_holds WHERE id = :'H1'), 'RC-03a POSITIVE: a hold is created ACTIVE with no release fields');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-01-01 10:30+00', '2090-01-01 11:30+00')$q$, :'A', :'R4'),
  '23P01', 'RC-03b NEGATIVE: an overlapping hold on the same resource is refused by the exclusion constraint');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-01-01 09:00+00', '2090-01-01 12:00+00')$q$, :'A', :'R4'),
  '23P01', 'RC-03c NEGATIVE: a hold that contains an existing hold is refused');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R4', '2090-01-01 11:00+00', '2090-01-01 12:00+00');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R4', '2090-01-01 09:00+00', '2090-01-01 10:00+00');
SELECT tt.assert((SELECT count(*) FROM core.resource_holds WHERE resource_id = :'R4') = 3, 'RC-03d POSITIVE: adjacent holds ([start, end)) never conflict');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R6', :'A', :'A1', 'COURT', 'COURT2', 'Court two');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R6', '2090-01-01 10:00+00', '2090-01-01 11:00+00');
SELECT tt.assert((SELECT count(*) FROM core.resource_holds WHERE starts_at = '2090-01-01 10:00+00') = 2, 'RC-03e POSITIVE: the same slot on another resource is free');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-01-02 11:00+00', '2090-01-02 10:00+00')$q$, :'A', :'R4'),
  '23514', 'RC-03f NEGATIVE: ends_at must be after starts_at');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-01-02 10:00+00', 'infinity')$q$, :'A', :'R4'),
  '23514', 'RC-03g NEGATIVE: an infinite range is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at, status, released_at, release_reason) VALUES (%L, %L, '2090-01-03 10:00+00', '2090-01-03 11:00+00', 'RELEASED', now(), 'DONE')$q$, :'A', :'R4'),
  '23000', 'RC-03h NEGATIVE: a hold cannot be created already released');
-- hierarchy: parent and child hold independently (documented behaviour, D-13), D-16 option A for ancestors
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R1', '2090-02-01 10:00+00', '2090-02-01 11:00+00');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R3', '2090-02-01 10:00+00', '2090-02-01 11:00+00');
SELECT tt.assert((SELECT count(*) FROM core.resource_holds WHERE starts_at = '2090-02-01 10:00+00') = 2,
  'RC-03i POSITIVE (documented independence): a hold on the pool and a hold on a descendant on the same slot both succeed; that conflict is D13''s (1E)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'INACTIVE' WHERE id = %L$q$, :'R2'), '23000', 'RC-03j NEGATIVE: a middle ancestor with a descendant''s future hold cannot be deactivated');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'ARCHIVED' WHERE id = %L$q$, :'R1'), '23000', 'RC-03k NEGATIVE: the root cannot be archived while a descendant has a future hold');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'INACTIVE' WHERE id = %L$q$, :'R4'), '23000', 'RC-03l NEGATIVE: a resource with its own future hold cannot be deactivated');
-- a hold that is already in the past is history: it does not stop deactivation
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R5', :'A', :'A1', 'ROOM', 'PASTROOM', 'Past');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R5', '2020-01-01 10:00+00', '2020-01-01 11:00+00');
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R5';
SELECT tt.assert((SELECT status FROM core.resources WHERE id = :'R5') = 'INACTIVE', 'RC-03m POSITIVE: a resource whose only ACTIVE hold is in the past can be deactivated');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-03-01 10:00+00', '2090-03-01 11:00+00')$q$, :'A', :'R5'),
  '23000', 'RC-03n NEGATIVE: a hold on an INACTIVE resource is refused');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'POOL', 'POOL1', 'Pool');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R2', :'A', :'A1', :'R1', 'ZONE', 'MID', 'Middle');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R3', :'A', :'A1', :'R2', 'ZONE', 'LEAF', 'Leaf');
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R2';
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-04-01 10:00+00', '2090-04-01 11:00+00')$q$, :'A', :'R3'),
  '23000', 'RC-03o NEGATIVE (D-16 A): a hold on a leaf is refused when its middle ancestor is INACTIVE, although the leaf itself is ACTIVE');
UPDATE core.resources SET status = 'ACTIVE' WHERE id = :'R2';
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R3', '2090-04-01 10:00+00', '2090-04-01 11:00+00');
SELECT tt.assert((SELECT count(*) FROM core.resource_holds) = 1, 'RC-03p POSITIVE: once every ancestor is ACTIVE again the leaf hold is accepted');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-04-02 10:00+00', '2090-04-02 11:00+00')$q$, :'A', '00000000-0000-7000-8000-0000000dffff'),
  '23000', 'RC-03q NEGATIVE: a hold on a resource that does not exist is refused');
ROLLBACK;
-- no verified actor: no hold (fail closed)
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'ROOM', 'ROOM1', 'Room');
SELECT set_config('app.actor_assertion', '', true);
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-05-01 10:00+00', '2090-05-01 11:00+00')$q$, :'A', :'R1'),
  '42501', 'RC-03r NEGATIVE: no verified actor, no hold (fail closed)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'INACTIVE' WHERE id = %L$q$, :'R1'), '42501', 'RC-03s NEGATIVE: no verified actor, no resource status change (fail closed)');
ROLLBACK;

-- ================================================================ RC-04 release (guarded UPDATE; permission resource.hold.release in the resource's branch)
BEGIN; SELECT tt.rc_grant(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'COURT', 'C1', 'Court in A1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'RA2', :'A', :'A2', 'COURT', 'C2', 'Court in A2');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R1', '2090-06-01 10:00+00', '2090-06-01 11:00+00');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'HA2', :'A', :'RA2', '2090-06-01 10:00+00', '2090-06-01 11:00+00');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H2', :'A', :'R1', '2090-06-02 10:00+00', '2090-06-02 11:00+00');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET ends_at = '2090-06-01 12:00+00' WHERE id = %L$q$, :'H1'), '42501', 'RC-04a NEGATIVE: the runtime cannot move a hold (column privilege)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'MOVED' WHERE id = %L$q$, :'H1'), '42501',
  'RC-04b NEGATIVE: the owner role holds no resource.hold.release, so the release is refused');
SELECT tt.as_actor(:'MGR');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'MOVED' WHERE id = %L$q$, :'HA2'), '42501',
  'RC-04c NEGATIVE: the permission is held for branch A1 only; a hold on a resource of A2 is refused');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'bad reason' WHERE id = %L$q$, :'H1'), '23514', 'RC-04d NEGATIVE: the reason format is enforced');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED' WHERE id = %L$q$, :'H1'), '23514', 'RC-04e NEGATIVE: a release needs a reason');
UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = :'H1';
SELECT tt.assert((SELECT status = 'RELEASED' AND released_at IS NOT NULL AND release_reason = 'CUSTOMER_CANCELLED' FROM core.resource_holds WHERE id = :'H1'),
  'RC-04f POSITIVE: an actor holding resource.hold.release in the branch releases the hold; the database sets released_at');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'AGAIN' WHERE id = %L$q$, :'H1'), '23000', 'RC-04g NEGATIVE: a second release is an error, never a silent success');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'ACTIVE', released_at = NULL, release_reason = NULL WHERE id = %L$q$, :'H1'), '23000', 'RC-04h NEGATIVE: a released hold is never reactivated');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R1', '2090-06-01 10:00+00', '2090-06-01 11:00+00');
SELECT tt.assert((SELECT count(*) FROM core.resource_holds WHERE resource_id = :'R1' AND status = 'ACTIVE' AND starts_at = '2090-06-01 10:00+00') = 1, 'RC-04i POSITIVE: a released slot can be taken again');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'ACTIVE' WHERE id = %L$q$, :'H2'), '23000', 'RC-04j NEGATIVE: ACTIVE -> ACTIVE is not a release');
SELECT set_config('app.actor_assertion', '', true);
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'NOACTOR' WHERE id = %L$q$, :'H2'), '42501', 'RC-04k NEGATIVE: no verified actor, no release (fail closed)');
ROLLBACK;

-- ================================================================ RC-05 tenant isolation
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'COURT', 'C1', 'A court');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R1', '2090-07-01 10:00+00', '2090-07-01 11:00+00');
SELECT core.set_tenant(:'B'); SELECT tt.as_actor(:'OWNB');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'RB', :'B', :'B1', 'COURT', 'C1', 'B court');
SELECT tt.assert((SELECT count(*) FROM core.resources) = 1 AND (SELECT count(*) FROM core.resource_holds) = 0, 'RC-05a tenant B sees only its own resource and none of A''s holds');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-07-01 10:00+00', '2090-07-01 11:00+00')$q$, :'B', :'R1'),
  '23000', 'RC-05b NEGATIVE: tenant B cannot take a hold on a resource of tenant A');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en) VALUES (%L, %L, 'ROOM', 'X', 'x')$q$, :'A', :'A1'), '42501', 'RC-05c NEGATIVE: writing a row of another tenant is refused by RLS');
SELECT tt.assert(tt.rows_affected(format($q$UPDATE core.resources SET status = 'INACTIVE' WHERE id = %L$q$, :'R1')) = 0, 'RC-05d tenant B cannot change a resource of tenant A (the row is invisible)');
SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.resources) = 1 AND (SELECT count(*) FROM core.resource_holds) = 1, 'RC-05e tenant A sees its own rows and not B''s');
ROLLBACK;

-- ================================================================ RC-06 audit (F-5): every write leaves a security.* row naming the verified actor, plus an ordinary row with the detail
BEGIN; SELECT tt.rc_grant(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'COURT', 'C1', 'Court');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R1', '2090-08-01 10:00+00', '2090-08-01 11:00+00');
UPDATE core.resources SET name_en = 'Renamed court' WHERE id = :'R1';
SELECT tt.as_actor(:'MGR');
UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = :'H1';
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'R1' AND action = 'security.resource.created' AND actor_id = :'OWN1' AND actor_type = 'USER') = 1,
  'RC-06a creating a resource writes security.resource.created naming the verified actor');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'H1' AND action = 'security.resource_hold.created' AND actor_id = :'OWN1') = 1
  AND (SELECT count(*) FROM core.audit_log WHERE resource_id = :'H1' AND action = 'security.resource_hold.released' AND actor_id = :'MGR' AND actor_type = 'USER') = 1,
  'RC-06b a hold creation and its release are audited with the actor of each step');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'R1' AND action = 'security.resource.updated') = 1, 'RC-06c a rename writes security.resource.updated');
SELECT tt.assert((SELECT details ->> 'reason' = 'CUSTOMER_CANCELLED' AND details ->> 'resource_id' = :'R1' AND details ->> 'from_status' = 'ACTIVE' AND details ->> 'to_status' = 'RELEASED' AND branch_id = :'A1'
                    FROM core.audit_log WHERE resource_id = :'H1' AND action = 'resource_hold.release'),
  'RC-06d the ordinary release row carries reason, resource, previous and new status and the branch');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action IN ('resource.create','resource_hold.create','resource.update') AND resource_id IN (:'R1', :'H1')) = 3, 'RC-06e the ordinary create and update rows exist');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES (%L, 'SYSTEM', 'security.resource_hold.released', 'resource_hold')$q$, :'A'), '42501',
  'RC-06f NEGATIVE: the runtime cannot forge a security.* audit row');
ROLLBACK;
-- RR-9: the release and its audit row are one transaction; if the audit insert fails the hold stays ACTIVE
CREATE OR REPLACE FUNCTION tt.rc_break_audit() RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
  IF NEW.action = 'security.resource_hold.released' THEN RAISE EXCEPTION 'induced audit failure' USING ERRCODE = 'P0001'; END IF;
  RETURN NEW;
END $fn$;
BEGIN; SELECT tt.rc_grant();
CREATE TRIGGER tt_rc_break_audit BEFORE INSERT ON core.audit_log FOR EACH ROW EXECUTE FUNCTION tt.rc_break_audit();
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'COURT', 'C1', 'Court');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R1', '2090-09-01 10:00+00', '2090-09-01 11:00+00');
SELECT tt.as_actor(:'MGR');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = %L$q$, :'H1'), 'P0001', 'RC-06g NEGATIVE (RR-9): an induced audit failure fails the release');
SELECT tt.assert((SELECT status = 'ACTIVE' AND released_at IS NULL FROM core.resource_holds WHERE id = :'H1'), 'RC-06h the hold stays ACTIVE when its audit row cannot be written (RR-9)');
ROLLBACK;
DROP FUNCTION tt.rc_break_audit();

-- ================================================================ RC-08 a three-level hierarchy, grandparent -> parent -> child (D-16 A: every ancestor, not only the parent) (closure patch)
BEGIN; SELECT tt.rc_grant(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'POOL', 'G1', 'Grandparent');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R2', :'A', :'A1', :'R1', 'ZONE', 'P1', 'Parent');
INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (:'R3', :'A', :'A1', :'R2', 'COURT', 'C1', 'Child');
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R1';
SELECT tt.assert((SELECT status FROM core.resources WHERE id = :'R1') = 'INACTIVE' AND (SELECT status FROM core.resources WHERE id = :'R2') = 'ACTIVE'
                 AND (SELECT status FROM core.resources WHERE id = :'R3') = 'ACTIVE', 'RC-08a the grandparent is INACTIVE while the parent and the child are still ACTIVE (the database does not cascade)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-11-01 10:00+00', '2090-11-01 11:00+00')$q$, :'A', :'R3'),
  '23000', 'RC-08b NEGATIVE (D-16 A): a hold on the grandchild is refused when the GRANDPARENT is INACTIVE, although the parent and the child are ACTIVE');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-11-01 10:00+00', '2090-11-01 11:00+00')$q$, :'A', :'R2'),
  '23000', 'RC-08c NEGATIVE (D-16 A): a hold on the parent is refused when its own parent is INACTIVE');
UPDATE core.resources SET status = 'ACTIVE' WHERE id = :'R1';
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R3', '2090-11-01 10:00+00', '2090-11-01 11:00+00');
SELECT tt.assert((SELECT status FROM core.resource_holds WHERE id = :'H1') = 'ACTIVE', 'RC-08d POSITIVE: once the grandparent is ACTIVE again the grandchild hold is accepted');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resources SET status = 'INACTIVE' WHERE id = %L$q$, :'R1'), '23000',
  'RC-08e NEGATIVE: the grandparent cannot be made INACTIVE while the grandchild has a future ACTIVE hold');
SELECT tt.as_actor(:'MGR');
UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = :'H1';
UPDATE core.resources SET status = 'INACTIVE' WHERE id = :'R1';
SELECT tt.assert((SELECT status FROM core.resources WHERE id = :'R1') = 'INACTIVE', 'RC-08f POSITIVE: after the grandchild hold is released the grandparent can be made INACTIVE');
UPDATE core.resources SET status = 'ARCHIVED' WHERE id = :'R1';
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-11-02 10:00+00', '2090-11-02 11:00+00')$q$, :'A', :'R3'),
  '23000', 'RC-08g NEGATIVE (D-16 A): a hold on the grandchild is refused when the GRANDPARENT is ARCHIVED');
ROLLBACK;

-- ================================================================ RC-09 release refused for another tenant and after the hold has already changed (closure patch for the D-14 ruling)
BEGIN; SELECT tt.rc_grant(); SELECT tt.rc_grant_b(); SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A'); SELECT tt.as_actor(:'OWN1');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'COURT', 'C1', 'Court in A1');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H1', :'A', :'R1', '2090-12-01 10:00+00', '2090-12-01 11:00+00');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'H2', :'A', :'R1', '2090-12-02 10:00+00', '2090-12-02 11:00+00');
SELECT tt.as_actor(:'MGR');
UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = :'H1';
SELECT released_at AS h1_released_at FROM core.resource_holds WHERE id = :'H1' \gset
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'SECOND_TRY' WHERE id = %L$q$, :'H1'), '23000',
  'RC-09a NEGATIVE: a hold that is already RELEASED cannot be released again, even by an actor who holds the permission');
SELECT tt.assert((SELECT release_reason = 'CUSTOMER_CANCELLED' AND released_at = :'h1_released_at'::timestamptz AND status = 'RELEASED' FROM core.resource_holds WHERE id = :'H1'),
  'RC-09b the refused second release changed nothing: the first reason and the first released_at stand');
-- tenant B: a real holder of the release permission in its own branch B1
SELECT core.set_tenant(:'B'); SELECT tt.as_actor(:'OWNB');
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'RB', :'B', :'B1', 'COURT', 'C1', 'B court');
INSERT INTO core.resource_holds (id, tenant_id, resource_id, starts_at, ends_at) VALUES (:'HB', :'B', :'RB', '2090-12-03 10:00+00', '2090-12-03 11:00+00');
UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'CUSTOMER_CANCELLED' WHERE id = :'HB';
SELECT tt.assert((SELECT status FROM core.resource_holds WHERE id = :'HB') = 'RELEASED', 'RC-09c POSITIVE (control): the tenant B actor holds resource.hold.release in B1 and releases a hold of its own tenant');
SELECT tt.assert(tt.rows_affected(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'WRONG_TENANT' WHERE id = %L$q$, :'H2')) = 0,
  'RC-09d NEGATIVE: with tenant B context a release of tenant A''s ACTIVE hold touches no row, although the actor holds the permission in tenant B (RLS)');
SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT status = 'ACTIVE' AND released_at IS NULL AND release_reason IS NULL FROM core.resource_holds WHERE id = :'H2'), 'RC-09e tenant A''s hold is still ACTIVE with no release fields after the tenant B attempt');
SELECT tt.as_actor(:'OWNB');
SELECT tt.expect_sqlstate(format($q$UPDATE core.resource_holds SET status = 'RELEASED', release_reason = 'WRONG_TENANT' WHERE id = %L$q$, :'H2'), '42501',
  'RC-09f NEGATIVE: under tenant A context an actor of tenant B (who holds the permission only in B) is refused the release of a tenant A hold');
SELECT tt.assert((SELECT status = 'ACTIVE' AND released_at IS NULL AND release_reason IS NULL FROM core.resource_holds WHERE id = :'H2'), 'RC-09g tenant A''s hold is still ACTIVE after the tenant B actor''s refused release');
ROLLBACK;

-- ================================================================ RC-07 the CHECK constraints stand alone (triggers off: session_replication_role = replica)
BEGIN; SET LOCAL session_replication_role = replica;
INSERT INTO core.resources (id, tenant_id, branch_id, resource_type, code, name_en) VALUES (:'R1', :'A', :'A1', 'ROOM', 'CK1', 'x');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en, status) VALUES (%L, %L, 'ROOM', 'CK2', 'x', 'ARCHIVED')$q$, :'A', :'A1'), '23514', 'RC-07a an ARCHIVED resource needs archived_at (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (tenant_id, branch_id, resource_type, code, name_en, status) VALUES (%L, %L, 'ROOM', 'CK3', 'x', 'GONE')$q$, :'A', :'A1'), '23514', 'RC-07b the resource status vocabulary is enforced (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resources (id, tenant_id, branch_id, parent_id, resource_type, code, name_en) VALUES (%L, %L, %L, %L, 'ROOM', 'CK4', 'x')$q$, :'R2', :'A', :'A1', :'R2'), '23514', 'RC-07c a resource is not its own parent (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at, status) VALUES (%L, %L, '2090-10-01 10:00+00', '2090-10-01 11:00+00', 'RELEASED')$q$, :'A', :'R1'), '23514', 'RC-07d a RELEASED hold needs released_at and a reason (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at, released_at) VALUES (%L, %L, '2090-10-01 10:00+00', '2090-10-01 11:00+00', now())$q$, :'A', :'R1'), '23514', 'RC-07e an ACTIVE hold has no release fields (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at, status, released_at, release_reason) VALUES (%L, %L, '2090-10-01 10:00+00', '2090-10-01 11:00+00', 'RELEASED', now(), 'bad')$q$, :'A', :'R1'), '23514', 'RC-07f the release reason format is enforced (CHECK alone)');
INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (:'A', :'R1', '2090-10-02 10:00+00', '2090-10-02 11:00+00');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at, status) VALUES (%L, %L, '2090-10-03 10:00+00', '2090-10-03 11:00+00', 'GONE')$q$, :'A', :'R1'), '23514', 'RC-07k the hold status vocabulary is enforced (CHECK alone)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.resource_holds (tenant_id, resource_id, starts_at, ends_at) VALUES (%L, %L, '2090-10-02 10:30+00', '2090-10-02 11:30+00')$q$, :'A', :'R1'), '23P01', 'RC-07g the exclusion constraint stands alone (guards off)');
SET LOCAL session_replication_role = origin;
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.resource_holds WHERE tenant_id = %L$q$, :'A'), '23000', 'RC-07h a hold is never deleted (the no-delete trigger refuses even a superuser session)');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.resources WHERE tenant_id = %L$q$, :'A'), '23000', 'RC-07j a resource is never deleted');
ROLLBACK;
SELECT tt.assert(NOT has_table_privilege('app_runtime', 'core.resources', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.resource_holds', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.resources', 'TRUNCATE'),
  'RC-07i the runtime can neither delete nor truncate either table');
