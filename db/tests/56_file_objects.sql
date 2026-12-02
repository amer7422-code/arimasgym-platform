-- 56_file_objects.sql: Phase 1C dose 1C-7 (owner instruction of 2026-12-02 21:15): FileObject metadata, tenant-scoped access. Migration 0021.
-- Ids FO-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
--   FO-01 structure, RLS, privileges   FO-02 creation and shape   FO-03 lifecycle and frozen fields   FO-04 tenant isolation (access tests)
--   FO-05 storage quota (M-22g, provisional)   FO-06 audit (F-5)   FO-07 CHECK constraints stand alone (guards off)
-- The values tested here (5 MiB photos, 10 MiB documents, the allowed types, the files.storage_bytes key) are PROVISIONAL (M-22 recommendations, not confirmed).
-- The database holds metadata only: nothing here proves that an object exists in a store, that a checksum matches, or that a URL expires.
-- Real rows, real triggers, real roles (app_runtime, platform_admin). Every block rolls back; nothing committed is left behind.
-- Uses the committed fixtures of 48_authorization.sql (users OWN1) and the tenants A and B; no existing fixture is changed.
\set ON_ERROR_STOP on
\set A  '00000000-0000-7000-8000-00000000000a'
\set B  '00000000-0000-7000-8000-00000000000b'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set F1 '00000000-0000-7000-8000-0000000f1001'
\set F2 '00000000-0000-7000-8000-0000000f1002'
\set F3 '00000000-0000-7000-8000-0000000f1003'
\set FB '00000000-0000-7000-8000-0000000f1b01'
\set P1 '00000000-0000-7000-8000-0000000f1d01'
\set SUBA '00000000-0000-7000-8000-0000000f1e01'
\set H1 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
\set H2 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'

-- ================================================================ FO-01 structure, RLS and privileges
SELECT tt.assert((SELECT relrowsecurity AND relforcerowsecurity AND relowner = 'app_migrator'::regrole FROM pg_class WHERE oid = 'core.file_objects'::regclass),
  'FO-01a file_objects has ROW LEVEL SECURITY enabled and FORCED, and the migration owner owns it');
SELECT tt.assert((SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename = 'file_objects' AND policyname = 'tenant_isolation') = 1, 'FO-01b the tenant_isolation policy exists');
SELECT tt.assert(has_table_privilege('app_runtime', 'core.file_objects', 'SELECT') AND has_table_privilege('app_runtime', 'core.file_objects', 'INSERT')
  AND NOT has_table_privilege('app_runtime', 'core.file_objects', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.file_objects', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.file_objects', 'status', 'UPDATE') AND has_column_privilege('app_runtime', 'core.file_objects', 'checksum_sha256', 'UPDATE')
  AND has_column_privilege('app_runtime', 'core.file_objects', 'delete_reason', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.file_objects', 'size_bytes', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.file_objects', 'object_key', 'UPDATE')
  AND NOT has_column_privilege('app_runtime', 'core.file_objects', 'available_at', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.file_objects', 'tenant_id', 'UPDATE'),
  'FO-01c the runtime reads and inserts; it may update only status, checksum and delete reason; it never deletes');
SELECT tt.assert(NOT has_table_privilege('platform_admin', 'core.file_objects', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.file_objects', 'INSERT')
  AND NOT has_table_privilege('public', 'core.file_objects', 'SELECT'), 'FO-01d the platform operator and PUBLIC have no access');
SELECT tt.assert(has_function_privilege('app_runtime', 'core.file_storage_used()', 'EXECUTE') AND NOT has_function_privilege('public', 'core.file_storage_used()', 'EXECUTE')
  AND NOT has_function_privilege('app_runtime', 'core.file_objects_guard()', 'EXECUTE') AND NOT has_function_privilege('platform_admin', 'core.file_storage_used()', 'EXECUTE'),
  'FO-01e only the runtime may call file_storage_used; the guard function is not callable');
SELECT tt.assert((SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core' AND p.proname IN ('file_objects_guard','file_storage_used') AND p.prosecdef) = 0,
  'FO-01f the two new functions are SECURITY INVOKER (the SECURITY DEFINER list of S05 is unchanged)');

-- ================================================================ FO-02 creation and shape (runtime role, tenant A)
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes)
  VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'front.jpg', 'image/jpeg', 120000);
SELECT tt.assert((SELECT status = 'PENDING' AND checksum_sha256 IS NULL AND available_at IS NULL AND deleted_at IS NULL FROM core.file_objects WHERE id = :'F1'), 'FO-02a POSITIVE: a file object is created PENDING with no checksum');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, 'PHOTO', 'other/path', 'x.jpg', 'image/jpeg', 10)$q$, :'A'), '23514', 'FO-02b NEGATIVE: the object key is derived (tenant/id); a client path is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'x.jpg', 'image/jpeg', 10)$q$, :'F2', :'A', :'B' || '/' || :'F2'), '23514', 'FO-02c NEGATIVE: a key under another tenant prefix is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'x.exe', 'application/x-msdownload', 10)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23514', 'FO-02d NEGATIVE: a content type outside the allowlist is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'DOCUMENT', %L, 'x.png', 'image/png', 10)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23514', 'FO-02e NEGATIVE: a document must be a PDF');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'x.jpg', 'image/jpeg', 5242881)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23514', 'FO-02f NEGATIVE: a photo over 5 MiB is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'DOCUMENT', %L, 'x.pdf', 'application/pdf', 10485761)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23514', 'FO-02g NEGATIVE: a document over 10 MiB is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'x.jpg', 'image/jpeg', 0)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23514', 'FO-02h NEGATIVE: an empty file is refused');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F2', :'A', 'PHOTO', :'A' || '/' || :'F2', 'edge.png', 'image/png', 5242880);
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F3', :'A', 'DOCUMENT', :'A' || '/' || :'F3', 'contract.pdf', 'application/pdf', 10485760);
SELECT tt.assert((SELECT count(*) FROM core.file_objects) = 3, 'FO-02i POSITIVE: exactly 5 MiB (photo) and 10 MiB (document) are accepted');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'a/b.jpg', 'image/jpeg', 10)$q$, :'FB', :'A', :'A' || '/' || :'FB'), '23514', 'FO-02j NEGATIVE: a file name with a path separator is refused (the key is valid, so only the name rule can fire)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'VIDEO', %L, 'a.mp4', 'video/mp4', 10)$q$, :'FB', :'A', :'A' || '/' || :'FB'), '23514', 'FO-02k NEGATIVE: only PHOTO and DOCUMENT exist (M-22c, provisional; the key is valid)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', 'AVAILABLE', %L, 'x.jpg', 'image/jpeg', 10)$q$, :'FB', :'A', :'A' || '/' || :'FB'), '23000', 'FO-02l NEGATIVE: a file cannot be created AVAILABLE (the guard stops it before the table checks)');
ROLLBACK;

-- ================================================================ FO-03 lifecycle and frozen fields
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'front.jpg', 'image/jpeg', 120000);
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F2', :'A', 'DOCUMENT', :'A' || '/' || :'F2', 'a.pdf', 'application/pdf', 3000);
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'AVAILABLE' WHERE id = %L$q$, :'F1'), '23000', 'FO-03a NEGATIVE: PENDING -> AVAILABLE needs the verified checksum');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'AVAILABLE', checksum_sha256 = 'XYZ' WHERE id = %L$q$, :'F1'), '23514', 'FO-03b NEGATIVE: a checksum is 64 lower-case hex characters');
UPDATE core.file_objects SET status = 'AVAILABLE', checksum_sha256 = :'H1' WHERE id = :'F1';
SELECT tt.assert((SELECT status = 'AVAILABLE' AND checksum_sha256 = :'H1' AND available_at IS NOT NULL FROM core.file_objects WHERE id = :'F1'), 'FO-03c POSITIVE: PENDING -> AVAILABLE with a checksum; the database sets the time');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET checksum_sha256 = %L WHERE id = %L$q$, :'H2', :'F1'), '23000', 'FO-03d NEGATIVE: the checksum is set once and never changes');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'PENDING' WHERE id = %L$q$, :'F1'), '23000', 'FO-03e NEGATIVE: AVAILABLE cannot go back to PENDING');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET size_bytes = 5 WHERE id = %L$q$, :'F1'), '42501', 'FO-03f NEGATIVE: the runtime has no privilege to change the size');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET object_key = 'x' WHERE id = %L$q$, :'F1'), '42501', 'FO-03g NEGATIVE: the runtime has no privilege to change the key');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET available_at = now() WHERE id = %L$q$, :'F2'), '42501', 'FO-03h NEGATIVE: the runtime cannot set the availability time');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'DELETED' WHERE id = %L$q$, :'F1'), '23514', 'FO-03i NEGATIVE: deleting needs a reason (3 to 200 characters)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'x' WHERE id = %L$q$, :'F1'), '23514', 'FO-03j NEGATIVE: a one-character reason is refused');
UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'replaced by a newer photo' WHERE id = :'F1';
SELECT tt.assert((SELECT status = 'DELETED' AND deleted_at IS NOT NULL AND checksum_sha256 = :'H1' FROM core.file_objects WHERE id = :'F1'), 'FO-03k POSITIVE: AVAILABLE -> DELETED keeps the checksum and sets the time');
SELECT tt.expect_sqlstate(format($q$UPDATE core.file_objects SET status = 'AVAILABLE', checksum_sha256 = %L WHERE id = %L$q$, :'H1', :'F1'), '23000', 'FO-03l NEGATIVE: a deleted file object is final');
UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'upload abandoned' WHERE id = :'F2';
SELECT tt.assert((SELECT status = 'DELETED' AND checksum_sha256 IS NULL FROM core.file_objects WHERE id = :'F2'), 'FO-03m POSITIVE: a PENDING file can be deleted (abandoned upload) without a checksum');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.file_objects WHERE id = %L$q$, :'F1'), '42501', 'FO-03n NEGATIVE: the runtime cannot physically delete');
RESET ROLE;
SELECT tt.expect_error(format($q$DELETE FROM core.file_objects WHERE id = %L$q$, :'F1'), 'FO-03o NEGATIVE: not even the owner path can delete a row (forbid_mutation trigger)');
SELECT tt.expect_error(format($q$UPDATE core.file_objects SET size_bytes = 5 WHERE id = %L$q$, :'F1'), 'FO-03p NEGATIVE: the guard refuses a size change even for a superuser');
SELECT tt.expect_error(format($q$UPDATE core.file_objects SET tenant_id = %L WHERE id = %L$q$, :'B', :'F1'), 'FO-03q NEGATIVE: the tenant of a row never changes');
ROLLBACK;

-- FO-03r: the touch trigger overwrites updated_at on UPDATE (set as the table owner, as EC-11 does; the runtime has no privilege on that column)
BEGIN; SELECT core.set_tenant(:'A');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'a.jpg', 'image/jpeg', 100);
UPDATE core.file_objects SET status = 'AVAILABLE', checksum_sha256 = :'H1', updated_at = '2000-01-01' WHERE id = :'F1';
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.file_objects WHERE id = :'F1'), 'FO-03r file_objects_touch overwrites updated_at on UPDATE');
ROLLBACK;

-- ================================================================ FO-04 tenant isolation (the access tests of the plan row)
BEGIN; SELECT core.set_tenant(:'A');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'a.jpg', 'image/jpeg', 100);
SELECT core.set_tenant(:'B');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'FB', :'B', 'PHOTO', :'B' || '/' || :'FB', 'b.jpg', 'image/jpeg', 100);
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.file_objects) = 1 AND (SELECT count(*) FROM core.file_objects WHERE id = :'FB') = 0, 'FO-04a POSITIVE: tenant A sees its own file and not the one of tenant B');
SELECT tt.assert(tt.rows_affected(format($q$UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'attempt' WHERE id = %L$q$, :'FB')) = 0, 'FO-04b NEGATIVE: tenant A cannot update a file of tenant B (0 rows)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'x.jpg', 'image/jpeg', 10)$q$, '00000000-0000-7000-8000-0000000f1b02', :'B', :'B' || '/00000000-0000-7000-8000-0000000f1b02'), '42501', 'FO-04c NEGATIVE: inside tenant A the runtime cannot write a row of tenant B');
SELECT tt.assert(core.file_storage_used() = 100, 'FO-04d the storage count of tenant A covers only tenant A');
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.file_objects) = 1 AND (SELECT count(*) FROM core.file_objects WHERE id = :'F1') = 0, 'FO-04e POSITIVE: tenant B sees only its own file');
RESET ROLE;
SELECT set_config('app.tenant_id', '', true);
SET LOCAL ROLE app_runtime;
SELECT tt.assert((SELECT count(*) FROM core.file_objects) = 0, 'FO-04f NEGATIVE: without a tenant context the runtime sees nothing');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, 'PHOTO', 'k', 'x.jpg', 'image/jpeg', 10)$q$, :'A'), '42501', 'FO-04g NEGATIVE: without a tenant context the runtime cannot write');
SELECT tt.expect_sqlstate($q$SELECT core.file_storage_used()$q$, '42501', 'FO-04h NEGATIVE: the storage count needs a tenant context');
RESET ROLE; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.file_objects$q$, '42501', 'FO-04i NEGATIVE: the platform operator cannot read file metadata');
ROLLBACK;

-- ================================================================ FO-05 storage quota (M-22g, provisional): files.storage_bytes
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'fo_quota', 'Quota plan', 'MONTHLY', 100000, 'SDG');
INSERT INTO core.plan_entitlements (plan_id, entitlement_key, limit_value) VALUES (:'P1', 'files.storage_bytes', 7000000);
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days');
SELECT core.apply_subscription(:'SUBA');
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'a.jpg', 'image/jpeg', 4000000);
SELECT tt.assert(core.file_storage_used() = 4000000, 'FO-05a POSITIVE: the used storage is the sum of the non-deleted files');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'b.jpg', 'image/jpeg', 4000000)$q$, :'F2', :'A', :'A' || '/' || :'F2'), '23000', 'FO-05b NEGATIVE: an insert that would pass the cap is refused');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F2', :'A', 'PHOTO', :'A' || '/' || :'F2', 'b.jpg', 'image/jpeg', 3000000);
SELECT tt.assert(core.file_storage_used() = 7000000, 'FO-05c POSITIVE: exactly the cap is accepted');
UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'freeing space' WHERE id = :'F1';
SELECT tt.assert(core.file_storage_used() = 3000000, 'FO-05d a deleted file stops counting against the quota');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F3', :'A', 'PHOTO', :'A' || '/' || :'F3', 'c.jpg', 'image/jpeg', 4000000);
SELECT tt.assert(core.file_storage_used() = 7000000, 'FO-05e POSITIVE: after a deletion the space can be used again');
SELECT core.set_tenant(:'B');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'FB', :'B', 'DOCUMENT', :'B' || '/' || :'FB', 'd.pdf', 'application/pdf', 9000000);
SELECT tt.assert(core.file_storage_used() = 9000000, 'FO-05f POSITIVE: a tenant without the entitlement has no cap (and tenant A cap does not apply to it)');
ROLLBACK;

-- ================================================================ FO-06 audit (F-5): every change leaves a security.file_object.* row
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.as_actor(:'OWN1');
INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (:'F1', :'A', 'PHOTO', :'A' || '/' || :'F1', 'a.jpg', 'image/jpeg', 100);
UPDATE core.file_objects SET status = 'AVAILABLE', checksum_sha256 = :'H1' WHERE id = :'F1';
UPDATE core.file_objects SET status = 'DELETED', delete_reason = 'obsolete' WHERE id = :'F1';
RESET ROLE;
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'F1' AND action = 'security.file_object.created' AND actor_id = :'OWN1' AND actor_type = 'USER') = 1, 'FO-06a creating a file object is audited, with the verified actor');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'F1' AND action = 'security.file_object.available' AND actor_id = :'OWN1') = 1, 'FO-06b the transition to AVAILABLE is audited');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE tenant_id = :'A' AND resource_id = :'F1' AND action = 'security.file_object.deleted' AND actor_id = :'OWN1') = 1, 'FO-06c the deletion is audited');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'F1' AND details::text LIKE '%a.jpg%') = 0, 'FO-06d the audit row carries no file name (it names ids and states only)');
ROLLBACK;

-- ================================================================ FO-07 the CHECK constraints stand alone (guards off: session_replication_role = replica)
BEGIN; SELECT core.set_tenant(:'A'); SET LOCAL session_replication_role = replica;
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'VIDEO', %L, 'a.mp4', 'video/mp4', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_kind_check', 'FO-07a CHECK: kind is PHOTO or DOCUMENT');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', 'LOST', %L, 'a.jpg', 'image/jpeg', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_status_check', 'FO-07b CHECK: status is PENDING, AVAILABLE or DELETED');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', 'wrong', 'a.jpg', 'image/jpeg', 10)$q$, :'F1', :'A'), 'file_objects_key_check', 'FO-07c CHECK: the key equals tenant/id');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, '', 'image/jpeg', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_name_check', 'FO-07d CHECK: a file name is 1 to 255 characters without separators or control characters');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, E'a\nb.jpg', 'image/jpeg', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_name_check', 'FO-07e CHECK: a control character in the name is refused');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'a.jpg', 'text/html', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_content_type_check', 'FO-07f CHECK: the content type belongs to the kind allowlist');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', %L, 'a.jpg', 'image/jpeg', 9999999)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_size_check', 'FO-07g CHECK: the size is positive and within the kind limit');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, object_key, original_name, content_type, size_bytes, checksum_sha256) VALUES (%L, %L, 'PHOTO', %L, 'a.jpg', 'image/jpeg', 10, 'ABC')$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_checksum_check', 'FO-07h CHECK: the checksum is 64 lower-case hex characters');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', 'AVAILABLE', %L, 'a.jpg', 'image/jpeg', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_available_check', 'FO-07i CHECK: AVAILABLE needs a checksum and an availability time');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes, checksum_sha256) VALUES (%L, %L, 'PHOTO', 'PENDING', %L, 'a.jpg', 'image/jpeg', 10, %L)$q$, :'F1', :'A', :'A' || '/' || :'F1', :'H1'), 'file_objects_pending_check', 'FO-07j CHECK: PENDING has no checksum');
SELECT tt.expect_constraint(format($q$INSERT INTO core.file_objects (id, tenant_id, kind, status, object_key, original_name, content_type, size_bytes) VALUES (%L, %L, 'PHOTO', 'DELETED', %L, 'a.jpg', 'image/jpeg', 10)$q$, :'F1', :'A', :'A' || '/' || :'F1'), 'file_objects_deleted_check', 'FO-07k CHECK: DELETED needs a time and a reason');
ROLLBACK;
