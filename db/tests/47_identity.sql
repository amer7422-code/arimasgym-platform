-- 47_identity.sql: Phase 1C dose 1C-1 (D01 identity). Every CHECK is violated on purpose (ids CK-<constraint>, using
-- tt.expect_constraint from 45), then isolation, privileges, device/principal pinning and refresh-token rotation are exercised.
-- Test ids ID-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set UA_STAFF '00000000-0000-7000-8000-0000000d0a01'
\set UA_MEMBER '00000000-0000-7000-8000-0000000d0a02'
\set UB_STAFF '00000000-0000-7000-8000-0000000d0b01'
\set DEV_A '00000000-0000-7000-8000-0000000de0a1'
\set SESS_A '00000000-0000-7000-8000-0000000ce0a1'
\set SESS_STAFF_A '00000000-0000-7000-8000-0000000ce0a2'
\set SESS_B '00000000-0000-7000-8000-0000000ce0b1'

-- ---- committed fixtures (superuser bypasses RLS)
INSERT INTO core.users (id, tenant_id, principal_type, email, display_name, status) VALUES
  (:'UA_STAFF', :'A', 'STAFF', 'owner@a.test', 'A owner', 'ACTIVE'),
  (:'UB_STAFF', :'B', 'STAFF', 'owner@a.test', 'B owner (same email, other tenant)', 'ACTIVE');
INSERT INTO core.users (id, tenant_id, principal_type, phone_e164, status) VALUES (:'UA_MEMBER', :'A', 'MEMBER', '+249912345678', 'ACTIVE');
INSERT INTO core.user_credentials (tenant_id, user_id, password_hash, algorithm) VALUES (:'A', :'UA_STAFF', 'argon2id$v=19$fixture-hash-value', 'argon2id');
INSERT INTO core.mobile_devices (id, tenant_id, user_id, platform, public_key) VALUES (:'DEV_A', :'A', :'UA_MEMBER', 'ANDROID', decode(repeat('11', 32), 'hex'));
INSERT INTO core.sessions (id, tenant_id, user_id, principal_type, device_id, expires_at) VALUES
  (:'SESS_A', :'A', :'UA_MEMBER', 'MEMBER', :'DEV_A', now() + interval '30 days'),
  (:'SESS_STAFF_A', :'A', :'UA_STAFF', 'STAFF', NULL, now() + interval '8 hours'),
  (:'SESS_B', :'B', :'UB_STAFF', 'STAFF', NULL, now() + interval '8 hours');
INSERT INTO core.refresh_tokens (tenant_id, session_id, token_hash, expires_at) VALUES
  (:'A', :'SESS_A', sha256('A-token-1'), now() + interval '30 days'),
  (:'B', :'SESS_B', sha256('B-token-1'), now() + interval '8 hours');
INSERT INTO core.mfa_factors (tenant_id, user_id, secret_ciphertext, confirmed_at) VALUES (:'A', :'UA_STAFF', decode('00ff00ff', 'hex'), now());

-- ---- CHECK constraints (each row violates exactly the named constraint)
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000a','ROBOT','x@a.test')$q$,
  'users_principal_type_check', 'CK-users_principal_type_check principal type STAFF or MEMBER');
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, email, status) VALUES ('00000000-0000-7000-8000-00000000000a','STAFF','s1@a.test','GONE')$q$,
  'users_status_check', 'CK-users_status_check status vocabulary');
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, phone_e164) VALUES ('00000000-0000-7000-8000-00000000000a','STAFF','+249900000001')$q$,
  'users_contact_check', 'CK-users_contact_check staff needs an email');
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000a','MEMBER','m@a.test')$q$,
  'users_contact_check', 'CK-users_contact_check member needs a phone');
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000a','STAFF','Upper@A.test')$q$,
  'users_email_check', 'CK-users_email_check email stored lower-case with one @');
SELECT tt.expect_constraint($q$INSERT INTO core.users (tenant_id, principal_type, phone_e164) VALUES ('00000000-0000-7000-8000-00000000000a','MEMBER','0912345678')$q$,
  'users_phone_check', 'CK-users_phone_check phone must be E.164');
SELECT tt.expect_constraint($q$INSERT INTO core.user_credentials (tenant_id, user_id, principal_type, password_hash, algorithm) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'MEMBER', 'argon2id$v=19$fixture-hash-value', 'argon2id')$q$,
  'user_credentials_principal_check', 'CK-user_credentials_principal_check credentials are staff only');
SELECT tt.expect_constraint($q$INSERT INTO core.user_credentials (tenant_id, user_id, password_hash, algorithm) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'argon2id$v=19$fixture-hash-value', 'md5')$q$,
  'user_credentials_algorithm_check', 'CK-user_credentials_algorithm_check argon2id or scrypt');
SELECT tt.expect_constraint($q$INSERT INTO core.user_credentials (tenant_id, user_id, password_hash, algorithm, failed_attempts) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'argon2id$v=19$fixture-hash-value', 'argon2id', -1)$q$,
  'user_credentials_failed_attempts_check', 'CK-user_credentials_failed_attempts_check not negative');
SELECT tt.expect_constraint($q$INSERT INTO core.user_credentials (tenant_id, user_id, password_hash, algorithm) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'short', 'argon2id')$q$,
  'user_credentials_hash_check', 'CK-user_credentials_hash_check hash is not a bare password');
SELECT tt.expect_constraint($q$INSERT INTO core.mobile_devices (tenant_id, user_id, principal_type, platform, public_key) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'STAFF', 'ANDROID', decode(repeat('22',32),'hex'))$q$,
  'mobile_devices_principal_check', 'CK-mobile_devices_principal_check devices are member only');
SELECT tt.expect_constraint($q$INSERT INTO core.mobile_devices (tenant_id, user_id, platform, public_key) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'WEB', decode(repeat('23',32),'hex'))$q$,
  'mobile_devices_platform_check', 'CK-mobile_devices_platform_check ANDROID or IOS');
SELECT tt.expect_constraint($q$INSERT INTO core.mobile_devices (tenant_id, user_id, platform, public_key) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'IOS', decode(repeat('24',31),'hex'))$q$,
  'mobile_devices_public_key_check', 'CK-mobile_devices_public_key_check Ed25519 key is 32 bytes');
SELECT tt.expect_constraint($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, expires_at) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'ROBOT', now())$q$,
  'sessions_principal_type_check', 'CK-sessions_principal_type_check STAFF or MEMBER');
SELECT tt.expect_constraint($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, expires_at) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'MEMBER', now())$q$,
  'sessions_device_member_check', 'CK-sessions_device_member_check member session needs a device');
SELECT tt.expect_constraint($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, device_id, expires_at) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'STAFF', gen_random_uuid(), now())$q$,
  'sessions_device_member_check', 'CK-sessions_device_member_check staff session has no device');
SELECT tt.expect_constraint($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, expires_at, revoked_at) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'STAFF', now(), now())$q$,
  'sessions_revoked_check', 'CK-sessions_revoked_check revoked_at and reason come together');
SELECT tt.expect_constraint($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, expires_at, revoked_at, revoked_reason) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'STAFF', now(), now(), 'BORED')$q$,
  'sessions_revoked_reason_check', 'CK-sessions_revoked_reason_check reason vocabulary');
SELECT tt.expect_constraint($q$INSERT INTO core.refresh_tokens (tenant_id, session_id, token_hash, expires_at) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), decode(repeat('33',31),'hex'), now())$q$,
  'refresh_tokens_hash_check', 'CK-refresh_tokens_hash_check token hash is a 32-byte SHA-256');
SELECT tt.expect_constraint($q$INSERT INTO core.mfa_factors (tenant_id, user_id, principal_type, secret_ciphertext) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'MEMBER', decode('00','hex'))$q$,
  'mfa_factors_principal_check', 'CK-mfa_factors_principal_check MFA is staff only');
SELECT tt.expect_constraint($q$INSERT INTO core.mfa_factors (tenant_id, user_id, kind, secret_ciphertext) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), 'SMS', decode('00','hex'))$q$,
  'mfa_factors_kind_check', 'CK-mfa_factors_kind_check TOTP only');
SELECT tt.expect_constraint($q$INSERT INTO core.mfa_factors (tenant_id, user_id, secret_ciphertext, last_used_counter) VALUES ('00000000-0000-7000-8000-00000000000a', gen_random_uuid(), decode('00','hex'), -1)$q$,
  'mfa_factors_counter_check', 'CK-mfa_factors_counter_check not negative');

-- ---- ID-01..03 isolation on one session across transactions
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.users) = 2 AND (SELECT bool_and(tenant_id = :'A'::uuid) FROM core.users), 'ID-01a tenant A sees only its 2 users');
SELECT tt.assert((SELECT count(*) FROM core.sessions) = 2 AND (SELECT count(*) FROM core.refresh_tokens) = 1, 'ID-01b tenant A sees only its sessions and refresh tokens');
SELECT tt.assert((SELECT count(*) FROM core.user_credentials) = 1 AND (SELECT count(*) FROM core.mobile_devices) = 1 AND (SELECT count(*) FROM core.mfa_factors) = 1, 'ID-01c tenant A sees only its credentials, devices and MFA factors');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.assert((SELECT count(*) FROM core.users) = 0 AND (SELECT count(*) FROM core.sessions) = 0 AND (SELECT count(*) FROM core.refresh_tokens) = 0, 'ID-02 no tenant context -> no identity rows visible (fail closed)');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_error($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000b','STAFF','intruder@b.test')$q$, 'ID-03a tenant A cannot insert a user into tenant B');
SELECT tt.assert((SELECT count(*) FROM core.users WHERE tenant_id = :'B') = 0, 'ID-03b tenant A cannot read tenant B users');
SELECT tt.expect_error($q$UPDATE core.users SET tenant_id = '00000000-0000-7000-8000-00000000000b' WHERE id = '00000000-0000-7000-8000-0000000d0a01'$q$, 'ID-03c a user cannot be moved to another tenant');
COMMIT;

-- ---- ID-04..06 uniqueness per tenant, and composite FKs pin the principal type
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_error($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000a','STAFF','owner@a.test')$q$, 'ID-04 users_tenant_email_uq same email twice in one tenant is rejected (the same email in another tenant exists as a fixture)');
SELECT tt.expect_error($q$INSERT INTO core.users (tenant_id, principal_type, phone_e164) VALUES ('00000000-0000-7000-8000-00000000000a','MEMBER','+249912345678')$q$, 'ID-05 users_tenant_phone_uq same phone twice in one tenant is rejected');
SELECT tt.expect_error($q$INSERT INTO core.user_credentials (tenant_id, user_id, password_hash, algorithm) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0a02','argon2id$v=19$fixture-hash-value','argon2id')$q$, 'ID-06a a member user cannot hold a password credential (composite FK pins STAFF)');
SELECT tt.expect_error($q$INSERT INTO core.mobile_devices (tenant_id, user_id, platform, public_key) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0a01','IOS',decode(repeat('44',32),'hex'))$q$, 'ID-06b a staff user cannot register a mobile device (composite FK pins MEMBER)');
SELECT tt.expect_error($q$INSERT INTO core.mfa_factors (tenant_id, user_id, secret_ciphertext) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0a02',decode('00','hex'))$q$, 'ID-06c a member user cannot hold an MFA factor');
SELECT tt.expect_error($q$INSERT INTO core.mobile_devices (tenant_id, user_id, platform, public_key) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0a02','IOS',decode(repeat('11',32),'hex'))$q$, 'ID-06d mobile_devices unique (tenant_id, public_key): the same device key cannot register twice');
SELECT tt.expect_error($q$INSERT INTO core.sessions (tenant_id, user_id, principal_type, expires_at) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0b01','STAFF', now() + interval '1 hour')$q$, 'ID-06e a session cannot point at a user of another tenant');
SELECT tt.expect_error($q$INSERT INTO core.mfa_factors (tenant_id, user_id, secret_ciphertext, confirmed_at) VALUES ('00000000-0000-7000-8000-00000000000a','00000000-0000-7000-8000-0000000d0a01',decode('00','hex'), now())$q$, 'ID-07 mfa_one_confirmed_idx a second confirmed factor for one user is rejected');
INSERT INTO core.mfa_factors (tenant_id, user_id, secret_ciphertext) VALUES (:'A', :'UA_STAFF', decode('00', 'hex'));
SELECT tt.assert((SELECT count(*) FROM core.mfa_factors WHERE user_id = :'UA_STAFF') = 2, 'ID-07b a pending (unconfirmed) factor may coexist with the confirmed one');
COMMIT;

-- ---- ID-08 privileges of app_runtime: no DELETE anywhere, token_hash is immutable, used_at is the only updatable token column
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_error('DELETE FROM core.users', 'ID-08a app_runtime cannot DELETE users');
SELECT tt.expect_error('DELETE FROM core.sessions', 'ID-08b app_runtime cannot DELETE sessions');
SELECT tt.expect_error('DELETE FROM core.refresh_tokens', 'ID-08c app_runtime cannot DELETE refresh tokens');
SELECT tt.expect_error('DELETE FROM core.user_credentials', 'ID-08d app_runtime cannot DELETE credentials');
SELECT tt.expect_error('DELETE FROM core.mobile_devices', 'ID-08e app_runtime cannot DELETE mobile devices');
SELECT tt.expect_error('DELETE FROM core.mfa_factors', 'ID-08f app_runtime cannot DELETE MFA factors');
SELECT tt.expect_error($q$UPDATE core.refresh_tokens SET token_hash = sha256('forged')$q$, 'ID-08g refresh token hash cannot be rewritten');
SELECT tt.expect_error($q$UPDATE core.refresh_tokens SET expires_at = now() + interval '10 years'$q$, 'ID-08h refresh token expiry cannot be extended');
UPDATE core.users SET display_name = 'renamed' WHERE id = :'UA_STAFF';
SELECT tt.assert((SELECT updated_at > created_at FROM core.users WHERE id = :'UA_STAFF'), 'ID-09 users_touch updated_at moves on UPDATE');
COMMIT;

-- ---- ID-10 platform_admin reads who exists and which sessions are live, nothing secret
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.assert((SELECT count(*) FROM core.users) >= 3 AND (SELECT count(*) FROM core.sessions) >= 3, 'ID-10a platform_admin reads users and sessions across tenants');
SELECT tt.expect_error('SELECT count(*) FROM core.user_credentials', 'ID-10b platform_admin cannot read password hashes');
SELECT tt.expect_error('SELECT count(*) FROM core.refresh_tokens', 'ID-10c platform_admin cannot read refresh token hashes');
SELECT tt.expect_error('SELECT count(*) FROM core.mfa_factors', 'ID-10d platform_admin cannot read MFA secrets');
SELECT tt.expect_error('SELECT count(*) FROM core.mobile_devices', 'ID-10e platform_admin cannot read device keys');
SELECT tt.expect_error($q$INSERT INTO core.users (tenant_id, principal_type, email) VALUES ('00000000-0000-7000-8000-00000000000a','STAFF','pa@a.test')$q$, 'ID-10f platform_admin cannot create users');
COMMIT;

-- ---- ID-11 rotation: rotate, reuse detection, revoked session, unknown, expired, cross-tenant, no context
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-token-1'), sha256('A-token-2'), now() + interval '30 days')) = 'ROTATED', 'ID-11a first rotation succeeds');
SELECT tt.assert((SELECT count(*) FROM core.refresh_tokens WHERE session_id = :'SESS_A') = 2 AND (SELECT used_at IS NOT NULL FROM core.refresh_tokens WHERE token_hash = sha256('A-token-1')), 'ID-11b the old token is marked used and a new one exists');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-token-2'), sha256('A-token-3'), now() + interval '30 days')) = 'ROTATED', 'ID-11c the new token rotates again');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-token-1'), sha256('A-token-x'), now() + interval '30 days')) = 'REUSE_DETECTED', 'ID-11d presenting an already-used token is detected as reuse');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT revoked_reason FROM core.sessions WHERE id = :'SESS_A') = 'REUSE_DETECTED', 'ID-11e the revoke done on reuse is committed (the function returns, it does not raise)');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-token-3'), sha256('A-token-y'), now() + interval '30 days')) = 'REVOKED', 'ID-11f after reuse even the newest token of the family is refused');
SELECT tt.assert((SELECT count(*) FROM core.refresh_tokens WHERE token_hash IN (sha256('A-token-x'), sha256('A-token-y'))) = 0, 'ID-11g a refused rotation issues no token');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('never-issued'), sha256('z'), now() + interval '1 day')) = 'UNKNOWN', 'ID-11h unknown token');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-token-3'), sha256('z2'), now() + interval '1 day')) = 'UNKNOWN', 'ID-11i tenant B cannot rotate tenant A token (RLS hides it)');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('B-token-1'), sha256('B-token-2'), now() + interval '7 days')) = 'ROTATED', 'ID-11j tenant B rotates its own token');
SELECT tt.assert((SELECT expires_at <= now() + interval '8 hours' FROM core.refresh_tokens WHERE token_hash = sha256('B-token-2')), 'ID-11k a new token never outlives its session');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_error($q$SELECT * FROM core.rotate_refresh_token(sha256('A-token-3'), sha256('z3'), now())$q$, 'ID-11l rotation without a tenant context raises');
COMMIT;
INSERT INTO core.refresh_tokens (tenant_id, session_id, token_hash, expires_at) VALUES (:'A', :'SESS_STAFF_A', sha256('A-staff-old'), now() - interval '1 minute');
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT status FROM core.rotate_refresh_token(sha256('A-staff-old'), sha256('A-staff-new'), now() + interval '1 hour')) = 'EXPIRED', 'ID-11m an expired token is refused');
COMMIT;

-- ---- ID-15/ID-16 trigger behaviour on every identity table (superuser, so RLS and grants do not mask the trigger)
DO $$
DECLARE t text; got text;
BEGIN
  FOREACH t IN ARRAY ARRAY['users','user_credentials','mobile_devices','sessions','mfa_factors'] LOOP
    EXECUTE format($f$UPDATE core.%I SET updated_at = '2000-01-01'$f$, t);
    EXECUTE format($f$SELECT bool_and(updated_at > '2001-01-01') FROM core.%I$f$, t) INTO got;
    PERFORM tt.assert(got = 'true', 'ID-15 ' || t || '_touch overwrites updated_at on UPDATE');
  END LOOP;
  FOREACH t IN ARRAY ARRAY['users','user_credentials','mobile_devices','sessions','refresh_tokens','mfa_factors'] LOOP
    BEGIN
      EXECUTE format($f$UPDATE core.%I SET tenant_id = '00000000-0000-7000-8000-00000000000b'$f$, t);
      got := 'no error';
    EXCEPTION WHEN OTHERS THEN got := SQLSTATE;
    END;
    PERFORM tt.assert(got = '23000', 'ID-16 ' || t || '_tenant_immutable refuses a tenant change (trigger SQLSTATE 23000, got ' || got || ')');
  END LOOP;
END $$;

-- ---- ID-12 object-level coverage for the inventory (trigger, function, grant, rls names are mapped to these ids)
SELECT tt.assert((SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND NOT t.tgisinternal AND c.relname IN ('users','user_credentials','mobile_devices','sessions','refresh_tokens','mfa_factors')) = 11,
  'ID-12 eleven touch/tenant-immutability triggers exist on the six identity tables');
SELECT tt.assert(NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'core.rotate_refresh_token(bytea,bytea,timestamptz)'::regprocedure), 'ID-13 rotate_refresh_token is SECURITY INVOKER (RLS applies to it)');
SELECT tt.assert((SELECT proacl IS NOT NULL AND NOT EXISTS (SELECT 1 FROM aclexplode(proacl) a WHERE a.grantee = 0)
                    FROM pg_proc WHERE oid = 'core.rotate_refresh_token(bytea,bytea,timestamptz)'::regprocedure),
  'ID-14 rotate_refresh_token is not executable by PUBLIC');
