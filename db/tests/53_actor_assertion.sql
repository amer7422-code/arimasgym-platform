-- 53_actor_assertion.sql: follow-up F-5 (migration 0017), trusted actor identity and audit enforcement for the privileged person operations.
-- Ids AA-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
-- Real roles (app_runtime, platform_admin), real signed assertions (tt.mint stands in for the issuer; src/security/actor-assertion.ts is the real one,
-- cross-checked by db/ci/actor_assertion_interop.sh). Every block rolls back unless it says it commits.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set M1 '00000000-0000-7000-8000-0000000f0a21'
\set M2 '00000000-0000-7000-8000-0000000f0a22'
\set M3 '00000000-0000-7000-8000-0000000f0a23'
\set M4 '00000000-0000-7000-8000-0000000f0a24'
\set S  '00000000-0000-7000-8000-0000000c1001'
\set T  '00000000-0000-7000-8000-0000000c1002'

-- ================================================================ helpers (committed, test database only)
-- Signs ANY payload text with the test key (or another secret): the way to build malformed and out-of-policy assertions.
CREATE OR REPLACE FUNCTION tt.mint_raw(p_payload text, p_secret bytea DEFAULT NULL) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_payload text := tt.b64url(convert_to(p_payload, 'UTF8'));
  v_secret bytea := coalesce(p_secret, (SELECT k.secret FROM core.actor_assertion_keys k WHERE k.kid = 'test1'));
BEGIN
  RETURN v_payload || '.' || tt.b64url(core.hmac_sha256(v_secret, convert_to(v_payload, 'UTF8')));
END $$;

-- Runs as the CALLER (app_runtime): the assertion must be refused, leave no actor, and leave exactly one more trace row with this reason.
CREATE OR REPLACE FUNCTION tt.aa_refused(p_token text, p_reason text, p_msg text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  v_before bigint := (SELECT count(*) FROM core.actor_assertion_events WHERE reason = p_reason);
  v_res text := core.assume_actor(p_token);
BEGIN
  PERFORM tt.assert(v_res = 'REFUSED' AND core.current_actor_id() IS NULL
                    AND (SELECT count(*) FROM core.actor_assertion_events WHERE reason = p_reason) = v_before + 1,
                    p_msg || ' [reason ' || p_reason || ']');
END $$;
GRANT EXECUTE ON FUNCTION tt.mint_raw(text, bytea), tt.aa_refused(text, text, text) TO PUBLIC;

-- ================================================================ AA-01 HMAC-SHA256 against the RFC 4231 test vectors (cases 1, 2, 3, 4, 6, 7)
SELECT tt.assert(encode(core.hmac_sha256(decode(repeat('0b', 20), 'hex'), convert_to('Hi There', 'UTF8')), 'hex') = 'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7', 'AA-01a RFC 4231 test case 1');
SELECT tt.assert(encode(core.hmac_sha256(convert_to('Jefe', 'UTF8'), convert_to('what do ya want for nothing?', 'UTF8')), 'hex') = '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843', 'AA-01b RFC 4231 test case 2');
SELECT tt.assert(encode(core.hmac_sha256(decode(repeat('aa', 20), 'hex'), decode(repeat('dd', 50), 'hex')), 'hex') = '773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe', 'AA-01c RFC 4231 test case 3');
SELECT tt.assert(encode(core.hmac_sha256(decode('0102030405060708090a0b0c0d0e0f10111213141516171819', 'hex'), decode(repeat('cd', 50), 'hex')), 'hex') = '82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b', 'AA-01d RFC 4231 test case 4');
SELECT tt.assert(encode(core.hmac_sha256(decode(repeat('aa', 131), 'hex'), convert_to('Test Using Larger Than Block-Size Key - Hash Key First', 'UTF8')), 'hex') = '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54', 'AA-01e RFC 4231 test case 6 (key longer than the block size)');
SELECT tt.assert(encode(core.hmac_sha256(decode(repeat('aa', 131), 'hex'), convert_to('This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm.', 'UTF8')), 'hex') = '9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2', 'AA-01f RFC 4231 test case 7 (long key and long data)');

-- ================================================================ AA-02 the legitimate path
BEGIN; SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.assert(core.current_actor_id() IS NULL, 'AA-02a before any assertion there is no actor');
SELECT count(*) AS acc_before FROM core.actor_assertion_events WHERE outcome = 'ACCEPTED' AND claimed_actor_id = :'M1' \gset
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1')) = 'OK', 'AA-02b a valid assertion for this tenant is accepted');
SELECT tt.assert(core.current_actor_id() = :'M1', 'AA-02c current_actor_id answers the actor named by the verified assertion');
SELECT tt.assert((SELECT count(*) FROM core.actor_assertion_events WHERE outcome = 'ACCEPTED' AND claimed_actor_id = :'M1') = :acc_before + 1, 'AA-02d the acceptance is traced (exactly one more ACCEPTED event naming the actor)');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M2')) = 'OK' AND core.current_actor_id() = :'M2', 'AA-02e a second assertion moves the session to the second actor (one assumption at a time)');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M2', p_ttl => 300)) = 'OK', 'AA-02f the longest life the database accepts (300 seconds) is accepted');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate(format($q$SELECT core.assume_actor(%L)$q$, tt.mint(:'A', :'M1')), '42501', 'AA-02g assuming an actor without a tenant context raises (a programming error, not a forgery)');
ROLLBACK;

-- ================================================================ AA-03 every way an assertion can be wrong is refused, leaves no actor and leaves a trace
BEGIN;
INSERT INTO core.actor_assertion_keys (kid, secret) VALUES ('old1', decode(repeat('cd', 32), 'hex'));
SELECT tt.mint(:'A', :'M1', p_kid => 'old1') AS tok_old \gset
UPDATE core.actor_assertion_keys SET status = 'RETIRED', retired_at = now() WHERE kid = 'old1';
SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_secret => decode(repeat('cd', 32), 'hex')), 'bad_signature', 'AA-03a a signature made with another secret');
SELECT tt.aa_refused(split_part(tt.mint(:'A', :'M2'), '.', 1) || '.' || split_part(tt.mint(:'A', :'M1'), '.', 2), 'bad_signature', 'AA-03b the payload of one assertion with the signature of another (actor swapped to M2)');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_kid => 'nokey', p_secret => decode(repeat('cd', 32), 'hex')), 'unknown_key', 'AA-03c a key id the database does not hold');
SELECT tt.aa_refused(:'tok_old', 'unknown_key', 'AA-03d an assertion signed with a RETIRED key');
SELECT tt.aa_refused(tt.mint(:'B', :'M1'), 'tenant_mismatch', 'AA-03e an assertion for tenant B used in tenant A''s context');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_iat => floor(extract(epoch FROM now()))::bigint - 200), 'expired', 'AA-03f an expired assertion (issued 200 s ago, 60 s life)');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_iat => floor(extract(epoch FROM now()))::bigint + 120), 'not_yet_valid', 'AA-03g an assertion issued in the future (120 s ahead; 30 s clock skew is tolerated)');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_ttl => 301), 'ttl_invalid', 'AA-03h a correctly signed assertion that lives longer than 300 seconds');
SELECT tt.aa_refused(tt.mint(:'A', :'M1', p_ttl => 0), 'ttl_invalid', 'AA-03i an assertion that expires when it is issued');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1', p_iat => floor(extract(epoch FROM now()))::bigint + 25)) = 'OK', 'AA-03j an issuer clock 25 s ahead is inside the 30 s tolerance');
SELECT tt.aa_refused(NULL, 'malformed', 'AA-03k NULL');
SELECT tt.aa_refused('', 'malformed', 'AA-03l the empty string');
SELECT tt.aa_refused('garbage', 'malformed', 'AA-03m text without the two parts');
SELECT tt.aa_refused('a.b.c', 'malformed', 'AA-03n three parts');
SELECT tt.aa_refused(tt.mint_raw('not json'), 'malformed', 'AA-03o a signed payload that is not JSON');
SELECT tt.aa_refused(tt.mint_raw('[1,2,3]'), 'malformed', 'AA-03p a signed payload that is not an object');
SELECT tt.aa_refused(tt.mint_raw('{"v":2,"kid":"test1","t":"00000000-0000-7000-8000-00000000000a","a":"00000000-0000-7000-8000-0000000f0a21","j":"00000000-0000-7000-8000-0000000aaaa2","iat":1,"exp":2}'), 'malformed', 'AA-03q an unknown format version');
SELECT tt.aa_refused(tt.mint_raw('{"v":1,"kid":"test1","t":"00000000-0000-7000-8000-00000000000a","j":"00000000-0000-7000-8000-0000000aaaa3","iat":1,"exp":2}'), 'malformed', 'AA-03r a signed payload without an actor');
SELECT tt.aa_refused(tt.mint_raw('{"v":1,"kid":"test1","t":"00000000-0000-7000-8000-00000000000A","a":"00000000-0000-7000-8000-0000000f0a21","j":"00000000-0000-7000-8000-0000000aaaa4","iat":1,"exp":2}'), 'malformed', 'AA-03s an upper-case uuid (only the canonical lower-case form is accepted)');
SELECT tt.aa_refused(tt.mint_raw('{"v":1,"kid":"test1","t":"00000000-0000-7000-8000-00000000000a","a":"00000000-0000-7000-8000-0000000f0a21","j":"00000000-0000-7000-8000-0000000aaaa5","iat":"1","exp":2}'), 'malformed', 'AA-03t a time given as a string');
SELECT tt.aa_refused(repeat('A', 1100) || '.' || repeat('B', 43), 'malformed', 'AA-03u a token longer than 1024 characters');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1')) = 'OK' AND core.assume_actor('garbage') = 'REFUSED' AND core.current_actor_id() IS NULL, 'AA-03v a REFUSED attempt also ends the assumption that was in force: nothing stale survives a failure (fail closed)');
ROLLBACK;

-- ================================================================ AA-04 one-time ids: a captured assertion works once
BEGIN; SET LOCAL ROLE app_runtime;
SELECT core.set_tenant(:'A');
SELECT tt.mint(:'A', :'M1') AS tok_same \gset
SELECT tt.assert(core.assume_actor(:'tok_same') = 'OK' AND core.assume_actor(:'tok_same') = 'OK' AND core.current_actor_id() = :'M1', 'AA-04a the same assertion may be assumed again inside the transaction that first used it');
ROLLBACK;
SELECT tt.mint(:'A', :'M1') AS tok_once \gset
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(:'tok_once') = 'OK', 'AA-04b (commits) first use of the assertion in its own transaction');
COMMIT;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.aa_refused(:'tok_once', 'replayed', 'AA-04c the same assertion presented in a LATER transaction (replay)');
SELECT tt.assert((SELECT count(*) FROM core.actor_assertion_events WHERE outcome = 'ACCEPTED' AND claimed_actor_id = :'M1') >= 1, 'AA-04d the first acceptance is still in the trace');
COMMIT;
-- an assertion that was never committed (rolled back) was never spent
SELECT tt.mint(:'A', :'M2') AS tok_rb \gset
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(:'tok_rb') = 'OK', 'AA-04e first attempt (rolled back)');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(:'tok_rb') = 'OK', 'AA-04f an assertion whose transaction rolled back can be used again: nothing was committed under it');
ROLLBACK;

-- ================================================================ AA-05 the setting cannot be written by hand
SELECT tt.mint(:'A', :'M1') AS tok_cap \gset
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT set_config('app.actor_assertion', :'tok_cap', true);
SELECT tt.assert(core.current_actor_id() IS NULL, 'AA-05a a perfectly valid assertion written straight into the setting (skipping assume_actor) yields NO actor');
SELECT set_config('app.actor_assertion', tt.mint(:'A', :'M1', p_secret => decode(repeat('cd', 32), 'hex')), true);
SELECT tt.assert(core.current_actor_id() IS NULL, 'AA-05b a forged assertion written straight into the setting yields NO actor');
SELECT tt.assert(core.assume_actor(:'tok_cap') = 'OK' AND core.current_actor_id() = :'M1', 'AA-05c control: the same assertion through assume_actor works');
SELECT core.set_tenant(:'B');
SELECT tt.assert(core.current_actor_id() IS NULL, 'AA-05d switching the tenant context ends the assumption (the assertion is bound to its tenant)');
SELECT core.set_tenant(:'A');
SELECT tt.assert(core.current_actor_id() = :'M1', 'AA-05e switching back restores it: the binding is checked against the tenant of the moment, nothing is cached');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.as_actor(:'M1');
SELECT set_config('app.actor_assertion', tt.mint(:'A', :'M2'), true);
SELECT tt.assert(core.current_actor_id() IS NULL, 'AA-05f swapping the setting to a different valid assertion that was never assumed gives no actor (not even the earlier one)');
ROLLBACK;

-- ================================================================ AA-06 what the runtime role can and cannot touch
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.expect_sqlstate('SELECT secret FROM core.actor_assertion_keys', '42501', 'AA-06a the runtime cannot read the verification keys');
SELECT tt.expect_sqlstate('SELECT * FROM core.actor_assertion_keys', '42501', 'AA-06b the runtime cannot even list the key ids');
SELECT tt.expect_sqlstate('SELECT * FROM core.actor_assertion_uses', '42501', 'AA-06c the runtime cannot read the spent one-time ids');
SELECT tt.expect_sqlstate('INSERT INTO core.actor_assertion_uses (jti, tenant_id, actor_id, expires_at) VALUES (gen_random_uuid(), core.current_tenant_id(), core.current_tenant_id(), now())', '42501', 'AA-06d the runtime cannot spend (or pre-spend) a one-time id');
SELECT tt.expect_sqlstate('INSERT INTO core.actor_assertion_events (tenant_id, outcome, reason) VALUES (core.current_tenant_id(), ''ACCEPTED'', ''ok'')', '42501', 'AA-06e the runtime cannot write the trace itself');
SELECT tt.expect_sqlstate('UPDATE core.actor_assertion_events SET reason = ''ok''', '42501', 'AA-06f the runtime cannot rewrite the trace');
SELECT tt.expect_sqlstate('DELETE FROM core.actor_assertion_events', '42501', 'AA-06g the runtime cannot delete the trace');
SELECT tt.expect_sqlstate($q$SELECT core.hmac_sha256('\x00', '\x00')$q$, '42501', 'AA-06h the runtime cannot call the HMAC function');
SELECT tt.expect_sqlstate($q$SELECT * FROM core.verify_actor_assertion('x', core.current_tenant_id())$q$, '42501', 'AA-06i the runtime cannot call the verification function directly');
SELECT tt.expect_sqlstate('SELECT * FROM core.verified_actor()', '42501', 'AA-06j the runtime cannot call the internal verified_actor()');
SELECT tt.expect_sqlstate($q$SELECT core.record_actor_assertion_event(core.current_tenant_id(), 'ACCEPTED', 'ok', NULL, NULL, NULL)$q$, '42501', 'AA-06k the runtime cannot write a trace row through the internal function');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1')) = 'OK', 'AA-06l the runtime CAN call assume_actor (the entry point)');
SELECT tt.assert((SELECT count(*) FROM core.actor_assertion_events) >= 1, 'AA-06m the runtime reads the trace of its own tenant');
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.actor_assertion_events) = 0, 'AA-06n tenant B sees none of tenant A''s trace (row-level security)');
SELECT tt.expect_sqlstate('SET LOCAL session_replication_role = replica', '42501', 'AA-06o the runtime cannot switch off triggers for its session');
ROLLBACK;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate('SELECT * FROM core.actor_assertion_keys', '42501', 'AA-06p platform_admin cannot read the keys either');
SELECT tt.expect_sqlstate($q$SELECT core.assume_actor('x')$q$, '42501', 'AA-06q platform_admin cannot assume an actor');
ROLLBACK;
-- a hijacked search_path changes nothing: the definer functions fix their own
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SET LOCAL search_path = pg_temp, public;
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1')) = 'OK' AND core.current_actor_id() = :'M1', 'AA-06r with a caller search_path of pg_temp first the definer functions still resolve their own objects');
ROLLBACK;

-- ================================================================ AA-07 audit enforcement for the privileged steps
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.merge(:'T', :'S', 'audit enforcement', :'M1', :'M2', :'M3') AS op \gset
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE resource_id = :'op' AND action LIKE 'security.person_merge_operation.%') = 3, 'AA-07a propose, approve and execute each wrote one security.* audit row');
SELECT tt.assert((SELECT actor_id FROM core.audit_log WHERE resource_id = :'op' AND action = 'security.person_merge_operation.proposed') = :'M1'
              AND (SELECT actor_id FROM core.audit_log WHERE resource_id = :'op' AND action = 'security.person_merge_operation.approved') = :'M2'
              AND (SELECT actor_id FROM core.audit_log WHERE resource_id = :'op' AND action = 'security.person_merge_operation.executed') = :'M3', 'AA-07b each audit row names the VERIFIED actor of that step (M1, M2, M3)');
SELECT tt.assert((SELECT bool_and(actor_type = 'USER' AND (details ->> 'assertion_jti') ~ '^[0-9a-f-]{36}$') FROM core.audit_log WHERE resource_id = :'op' AND action LIKE 'security.person_merge_operation.%'), 'AA-07c every row records the one-time id of the assertion that carried it');
SELECT tt.assert((SELECT count(DISTINCT (details ->> 'assertion_jti')) FROM core.audit_log WHERE resource_id = :'op' AND action LIKE 'security.person_merge_operation.%') = 3, 'AA-07d three steps, three different assertions');
SELECT tt.unmerge(:'op', 'audit enforcement for the unmerge', :'M1', :'M2', :'M4') AS ures \gset
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action LIKE 'security.person_unmerge_operation.%' AND tenant_id = :'A') >= 3, 'AA-07e the unmerge steps are audited the same way');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'security.person_merge_operation.reversed' AND resource_id = :'op') = 1, 'AA-07f the reversal of the merge operation is audited too');
ROLLBACK;
BEGIN; SELECT core.set_tenant(:'A'); SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type) VALUES (core.current_tenant_id(), 'USER', '00000000-0000-7000-8000-0000000f0a21', 'security.person_merge_operation.executed', 'x')$q$, '42501', 'AA-07g the runtime cannot forge a security.* audit row');
SELECT tt.expect_sqlstate($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES (core.current_tenant_id(), 'SYSTEM', 'security.anything', 'x')$q$, '42501', 'AA-07h not even with another security.* action name');
INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES (core.current_tenant_id(), 'SYSTEM', 'person.control_row', 'x');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.control_row') = 1, 'AA-07i control: every other audit action is still writable by the runtime (nothing else changed)');
ROLLBACK;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$INSERT INTO core.audit_log (tenant_id, actor_type, action, resource_type) VALUES ('00000000-0000-7000-8000-00000000000a', 'PLATFORM_ADMIN', 'security.platform_forged', 'x')$q$, '42501', 'AA-07j platform_admin cannot forge a security.* audit row either');
ROLLBACK;
-- the audit row cannot be skipped by writing the operation row directly instead of calling the function
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by)
  VALUES (:'A', :'S', :'T', 'direct insert, no function', 'key-aa-07k-direct', :'M1');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'security.person_merge_operation.proposed' AND actor_id = :'M1') = 1, 'AA-07k writing the operation row directly (no function) still writes the audit row: it is a trigger on the table');
SELECT tt.expect_sqlstate('ALTER TABLE core.person_merge_operations DISABLE TRIGGER person_merge_operations_audit', '42501', 'AA-07l the runtime cannot disable the audit trigger (it does not own the table)');
SELECT tt.expect_sqlstate('DROP TRIGGER person_merge_operations_audit ON core.person_merge_operations', '42501', 'AA-07m nor drop it');
ROLLBACK;

-- ================================================================ AA-08 one session cannot be proposer, approver and executor (the impersonation tests of the owner's decision 3)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'impersonation attempt', 'key-aa-08-00001') AS op \gset
SELECT tt.expect_error(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), 'AA-08a the proposer cannot approve with the same assertion');
-- now the attacker tries to become M2 without the issuer
SELECT tt.aa_refused(tt.mint(:'A', :'M2', p_secret => decode(repeat('cd', 32), 'hex')), 'bad_signature', 'AA-08b becoming M2 with an assertion the attacker signed himself');
SELECT tt.expect_error(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), 'AA-08c after the failed attempt the session has NO actor and cannot approve at all');
SELECT set_config('app.actor_assertion', tt.mint(:'A', :'M2'), true);
SELECT tt.expect_error(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), 'AA-08d writing a genuine-looking M2 assertion into the setting (never assumed) does not make the session M2');
SELECT set_config('app.actor_id', :'M2', true);
SELECT tt.expect_error(format($q$SELECT core.person_merge_approve(%L)$q$, :'op'), 'AA-08e the old claim setting is dead');
SELECT tt.assert((SELECT approved_by FROM core.person_merge_operations WHERE id = :'op') IS NULL AND (SELECT status FROM core.person_merge_operations WHERE id = :'op') = 'PROPOSED', 'AA-08f nothing moved: the operation is still PROPOSED with no approver');
SELECT tt.expect_error(format($q$UPDATE core.person_merge_operations SET status = 'APPROVED', approved_by = %L, approved_at = now(), approval_fingerprint = core.person_merge_fingerprint(%L, %L, %L) WHERE id = %L$q$, :'M2', :'A', :'S', :'T', :'op'), 'AA-08g writing the approval columns by hand under a different identity is refused by the guard');
SELECT tt.as_actor(:'M2');
SELECT tt.assert(core.person_merge_approve(:'op') = 'APPROVED', 'AA-08h control: the genuine M2, through the issuer, can approve');
SELECT tt.expect_error(format($q$SELECT core.person_merge_execute(%L)$q$, :'op'), 'AA-08i the approver cannot execute with the same assertion');
ROLLBACK;
-- a captured assertion of the approver is useless to a second session once the approver has used it (committed)
BEGIN; SELECT tt.person_fixture_tables(); SELECT core.set_tenant(:'A'); SELECT tt.person_scenario(); SET LOCAL ROLE app_runtime;
SELECT tt.as_actor(:'M1');
SELECT core.person_merge_propose(:'S', :'T', 'replayed approver assertion', 'key-aa-08-00002') AS op2 \gset
SELECT tt.mint(:'A', :'M2') AS tok_m2 \gset
SELECT tt.assert(core.assume_actor(:'tok_m2') = 'OK' AND core.person_merge_approve(:'op2') = 'APPROVED', 'AA-08j the approver approves with a genuine assertion');
SELECT tt.assert(core.assume_actor(:'tok_m2') = 'OK' AND core.current_actor_id() = :'M2', 'AA-08k presenting the approver''s assertion again in its own transaction changes nothing: still the approver, no new identity');
ROLLBACK;

-- ================================================================ AA-09 keys: rotation overlap and retirement
BEGIN;
INSERT INTO core.actor_assertion_keys (kid, secret) VALUES ('rot2', decode(repeat('ef', 32), 'hex'));
SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1', p_kid => 'test1')) = 'OK' AND core.assume_actor(tt.mint(:'A', :'M2', p_kid => 'rot2', p_secret => decode(repeat('ef', 32), 'hex'))) = 'OK' AND core.current_actor_id() = :'M2', 'AA-09a during a rotation two ACTIVE keys both verify');
RESET ROLE;
UPDATE core.actor_assertion_keys SET status = 'RETIRED', retired_at = now() WHERE kid = 'rot2';
SET LOCAL ROLE app_runtime;
SELECT tt.aa_refused(tt.mint(:'A', :'M2', p_kid => 'rot2', p_secret => decode(repeat('ef', 32), 'hex')), 'unknown_key', 'AA-09b once retired, the old key verifies nothing (also for assertions that have not expired)');
ROLLBACK;
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_keys (kid, secret) VALUES ('short', decode('abcd', 'hex'))$q$, '23514', 'AA-09c a secret shorter than 32 bytes is refused');
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_keys (kid, secret) VALUES ('bad kid!', decode(repeat('ab', 32), 'hex'))$q$, '23514', 'AA-09d a key id outside [A-Za-z0-9_-] is refused');
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_keys (kid, secret, status) VALUES ('half', decode(repeat('ab', 32), 'hex'), 'RETIRED')$q$, '23514', 'AA-09e a RETIRED key must say when it was retired');

-- ================================================================ AA-10 limits that are documented, not hidden
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1', p_iat => floor(extract(epoch FROM now()))::bigint - 58, p_ttl => 60)) = 'OK', 'AA-10a an assertion with two seconds left is accepted');
SELECT pg_sleep(3);
SELECT tt.assert(core.current_actor_id() = :'M1', 'AA-10b KNOWN LIMIT: expiry is judged at the START of the transaction (now()), so a transaction may outlive the assertion that opened it; the 300 s cap and idle_in_transaction_session_timeout bound this');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.assume_actor(tt.mint(:'A', :'M1')) = 'OK', 'AA-10c a refusal trace written inside a transaction that then ROLLS BACK is lost from the table...');
SELECT core.assume_actor('garbage');
ROLLBACK;
SELECT tt.assert((SELECT count(*) FROM core.actor_assertion_events WHERE reason = 'malformed' AND tenant_id = :'A' AND occurred_at > now() - interval '5 seconds') = 0, 'AA-10d KNOWN LIMIT: ...because the caller owns the transaction. The server log (RAISE LOG) keeps every refusal; the table keeps the ones whose transaction commits');

-- ================================================================ AA-11 the catalog: who may call what, and the old claim is gone
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core' AND p.proname = 'set_actor'), 'AA-11a core.set_actor does not exist');
SELECT tt.assert(has_function_privilege('app_runtime', 'core.assume_actor(text)', 'EXECUTE') AND has_function_privilege('app_runtime', 'core.current_actor_id()', 'EXECUTE')
              AND NOT has_function_privilege('public', 'core.assume_actor(text)', 'EXECUTE') AND NOT has_function_privilege('public', 'core.current_actor_id()', 'EXECUTE')
              AND NOT has_function_privilege('platform_admin', 'core.assume_actor(text)', 'EXECUTE') AND NOT has_function_privilege('platform_admin', 'core.current_actor_id()', 'EXECUTE'), 'AA-11b the two entry points are executable by the runtime only');
SELECT tt.assert((SELECT bool_and(NOT has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE') AND NOT has_function_privilege('platform_admin', f, 'EXECUTE'))
                    FROM unnest(ARRAY['core.hmac_sha256(bytea,bytea)', 'core.verify_actor_assertion(text,uuid)', 'core.verified_actor()', 'core.record_actor_assertion_event(uuid,text,text,uuid,uuid,text)', 'core.person_operation_audit()', 'core.audit_log_protect_security()']) f), 'AA-11c every internal function is closed to the runtime, PUBLIC and platform_admin');
SELECT tt.assert((SELECT count(*) FROM pg_trigger WHERE tgname IN ('person_merge_operations_audit', 'person_unmerge_operations_audit', 'audit_log_protect_security') AND NOT tgisinternal AND tgenabled = 'O') = 3, 'AA-11d the two audit triggers and the security.* guard are present and enabled');
SELECT tt.assert(NOT has_table_privilege('app_runtime', 'core.actor_assertion_keys', 'SELECT') AND NOT has_table_privilege('public', 'core.actor_assertion_keys', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.actor_assertion_keys', 'SELECT')
              AND NOT has_table_privilege('app_runtime', 'core.actor_assertion_uses', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.actor_assertion_uses', 'INSERT')
              AND has_table_privilege('app_runtime', 'core.actor_assertion_events', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.actor_assertion_events', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.actor_assertion_events', 'UPDATE') AND NOT has_table_privilege('app_runtime', 'core.actor_assertion_events', 'DELETE'), 'AA-11e table privileges: keys and spent ids closed, events read-only for the runtime');

-- ================================================================ AA-12 constraints and append-only triggers of the new tables (tested as the table owner / superuser: the privileges are covered above)
BEGIN;
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_events (tenant_id, outcome, reason) VALUES ('00000000-0000-7000-8000-00000000000a', 'MAYBE', 'ok')$q$, '23514', 'AA-12a an event outcome other than ACCEPTED or REFUSED is refused');
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_events (tenant_id, outcome, reason) VALUES ('00000000-0000-7000-8000-00000000000a', 'REFUSED', 'Not A Reason!')$q$, '23514', 'AA-12b an event reason outside [a-z_]{2,40} is refused');
SELECT tt.expect_sqlstate($q$INSERT INTO core.actor_assertion_keys (kid, secret, status) VALUES ('stat1', decode(repeat('ab', 32), 'hex'), 'PAUSED')$q$, '23514', 'AA-12c a key status other than ACTIVE or RETIRED is refused');
INSERT INTO core.actor_assertion_events (tenant_id, outcome, reason) VALUES ('00000000-0000-7000-8000-00000000000a', 'REFUSED', 'aa_probe_reason');
SELECT tt.expect_error($q$UPDATE core.actor_assertion_events SET reason = 'changed' WHERE reason = 'aa_probe_reason'$q$, 'AA-12d the trace is append-only: no UPDATE, even for the owner');
SELECT tt.expect_error($q$DELETE FROM core.actor_assertion_events WHERE reason = 'aa_probe_reason'$q$, 'AA-12e the trace is append-only: no DELETE, even for the owner');
SELECT tt.expect_error('TRUNCATE core.actor_assertion_events', 'AA-12f the trace cannot be truncated');
ROLLBACK;
