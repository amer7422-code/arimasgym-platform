-- 49_person_consent.sql: Phase 1C dose 1C-4 (M-10 Person, merge, consent). Exit evidence of the dose: merge and uniqueness tests.
-- Ids PC-* are referenced by db/ci/unmodelled-coverage.map (gate item PG-05 criterion 4).
-- Real rows, real triggers, real roles (app_runtime, platform_admin); no mocked identities. Every block rolls back.
-- Uses the committed fixtures of 48_authorization.sql: tenant A users OWN1 (active staff), INV (invited), LCK (locked), DEL (deleted),
-- MEM (active member), and tenant B owner OWNB.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set OWN1 '00000000-0000-7000-8000-0000000f0a01'
\set INV  '00000000-0000-7000-8000-0000000f0a09'
\set LCK  '00000000-0000-7000-8000-0000000f0a0a'
\set DEL  '00000000-0000-7000-8000-0000000f0a0b'
\set MEM  '00000000-0000-7000-8000-0000000f0a0c'
\set OWNB '00000000-0000-7000-8000-0000000f0b01'
\set P1 '00000000-0000-7000-8000-0000000c0e01'
\set P2 '00000000-0000-7000-8000-0000000c0e02'
\set P3 '00000000-0000-7000-8000-0000000c0e03'
\set P4 '00000000-0000-7000-8000-0000000c0e04'
\set P5 '00000000-0000-7000-8000-0000000c0e05'
\set PB1 '00000000-0000-7000-8000-0000000c0eb1'
\set PHONE '+249912345678'

-- ================================================================ PC-01 uniqueness, phone normalisation, no cross-tenant identity
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name, phone_e164) VALUES (:'P1', :'A', 'Amal', :'PHONE');
SELECT tt.expect_message(format($q$INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (%L, 'Amal again', %L)$q$, :'A', :'PHONE'), '23505', '%persons_tenant_phone_active_uq%', 'PC-01a a second ACTIVE person with the same phone in the same tenant is refused (unique violation naming the index)');
INSERT INTO core.persons (tenant_id, display_name) VALUES (:'A', 'No phone 1'), (:'A', 'No phone 2');
SELECT tt.assert((SELECT count(*) FROM core.persons WHERE phone_e164 IS NULL) = 2, 'PC-01b persons without a phone are not duplicates of each other');
SELECT tt.assert(core.normalize_phone_e164('+249 (91) 234.5678') = :'PHONE' AND core.normalize_phone_e164('00249-912-345-678') = :'PHONE' AND core.normalize_phone_e164(:'PHONE') = :'PHONE', 'PC-01c normalize_phone_e164 strips spaces, dots, dashes and brackets and turns a leading 00 into +');
SELECT tt.assert(core.normalize_phone_e164('0912345678') IS NULL AND core.normalize_phone_e164('+0123456789') IS NULL AND core.normalize_phone_e164('abc') IS NULL AND core.normalize_phone_e164('') IS NULL AND core.normalize_phone_e164(NULL) IS NULL, 'PC-01d no default country is guessed: a local number, a leading +0, text, empty and NULL all give NULL');
SELECT tt.assert(core.find_person_by_phone('+249 91 234-5678') = :'P1' AND core.find_person_by_phone('00249912345678') = :'P1', 'PC-01e find_person_by_phone finds the person through any spelling of the number');
SELECT tt.assert(core.find_person_by_phone('+249900000000') IS NULL AND core.find_person_by_phone('nonsense') IS NULL AND core.find_person_by_phone(NULL) IS NULL, 'PC-01f an unknown, malformed or NULL number finds nobody');
-- the same human in another tenant is a different row, and the two tenants cannot see each other
SELECT core.set_tenant(:'B');
INSERT INTO core.persons (id, tenant_id, display_name, phone_e164) VALUES (:'PB1', :'B', 'Amal (tenant B)', :'PHONE');
SELECT tt.assert((SELECT count(*) FROM core.persons) = 1 AND core.find_person_by_phone(:'PHONE') = :'PB1', 'PC-01g the same phone in tenant B is accepted as a separate person and tenant B sees only its own row');
SELECT tt.expect_error(format($q$INSERT INTO core.persons (tenant_id, display_name) VALUES (%L, 'smuggled')$q$, :'A'), 'PC-01h tenant B context cannot write a row of tenant A');
SELECT core.set_tenant(:'A');
SELECT tt.assert(core.find_person_by_phone(:'PHONE') = :'P1' AND (SELECT count(*) FROM core.persons WHERE id = :'PB1') = 0, 'PC-01i tenant A finds its own person and cannot see tenant B''s');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$SELECT core.find_person_by_phone('+249912345678')$q$, '42501', 'PC-01j find_person_by_phone raises with no tenant context');
SELECT tt.assert((SELECT count(*) FROM core.persons) = 0, 'PC-01k with no tenant context no person is visible');
ROLLBACK;

-- ================================================================ PC-02 merge: manual, audited, never automatic
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name, phone_e164) VALUES (:'P1', :'A', 'Amal', :'PHONE'), (:'P2', :'A', 'Amal A.', '+249911111111'), (:'P3', :'A', 'Third', '+249922222222');
SELECT tt.assert((SELECT count(*) FROM core.persons WHERE status = 'ACTIVE') = 3 AND (SELECT count(*) FROM core.person_merges) = 0, 'PC-02a nothing is merged automatically: two similar persons stay two ACTIVE rows until someone merges them');
SELECT core.merge_persons(:'P1', :'P2', :'OWN1', 'same person, second phone entry') AS mid \gset
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'P2') = 'MERGED' AND (SELECT merged_into FROM core.persons WHERE id = :'P2') = :'P1' AND (SELECT status FROM core.persons WHERE id = :'P1') = 'ACTIVE', 'PC-02b merge_persons marks the merged person MERGED into the survivor and leaves the survivor ACTIVE');
SELECT tt.assert((SELECT count(*) FROM core.person_merges WHERE id = :'mid' AND survivor_id = :'P1' AND merged_id = :'P2' AND merged_by = :'OWN1' AND reason = 'same person, second phone entry') = 1, 'PC-02c the merge record names survivor, merged person, actor and reason');
SELECT tt.assert((SELECT count(*) FROM core.audit_log WHERE action = 'person.merged' AND resource_type = 'person' AND resource_id = :'P1' AND actor_id = :'OWN1' AND actor_type = 'USER' AND details->>'merged_id' = :'P2' AND details->>'merge_id' = :'mid') = 1, 'PC-02d the merge wrote its audit row (actor, survivor, merged person, merge id)');
SELECT tt.assert((SELECT count(*) FROM core.persons) = 3, 'PC-02e nothing is deleted: the merged row is kept');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'again')$q$, :'P1', :'P2', :'OWN1'), '23000', 'PC-02f a MERGED person cannot be merged again');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'wrong way round')$q$, :'P2', :'P3', :'OWN1'), '23000', 'PC-02g a MERGED person cannot be the survivor');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'self merge')$q$, :'P3', :'P3', :'OWN1'), '23000', 'PC-02h a person cannot be merged into itself');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, '00000000-0000-7000-8000-0000000c0eff', %L, 'ghost')$q$, :'P3', :'OWN1'), '23000', 'PC-02i an unknown person cannot be merged');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'x')$q$, :'P3', :'P3', :'OWN1'), '23000', 'PC-02i2 (control) the refusal above did not depend on the reason text');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'ok')$q$, :'P1', :'P3', :'INV'), '42501', 'PC-02j an INVITED user cannot merge');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'ok')$q$, :'P1', :'P3', :'LCK'), '42501', 'PC-02k a LOCKED user cannot merge');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'ok')$q$, :'P1', :'P3', :'DEL'), '42501', 'PC-02l a deleted user cannot merge');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'ok')$q$, :'P1', :'P3', :'MEM'), '42501', 'PC-02m a member user cannot merge (staff only)');
SELECT tt.expect_sqlstate(format($q$SELECT core.merge_persons(%L, %L, %L, 'ok')$q$, :'P1', :'P3', :'OWNB'), '42501', 'PC-02n a user of another tenant cannot be the actor');
SELECT tt.expect_constraint(format($q$SELECT core.merge_persons(%L, %L, %L, 'no')$q$, :'P1', :'P3', :'OWN1'), 'person_merges_reason_check', 'PC-02o a merge needs a reason of at least three characters');
SELECT tt.assert((SELECT status FROM core.persons WHERE id = :'P3') = 'ACTIVE' AND (SELECT count(*) FROM core.person_merges) = 1, 'PC-02p every refused merge left the person ACTIVE and wrote no record');
-- the phone of a merged person is free again, the survivor keeps its own
INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (:'A', 'New holder', '+249911111111');
SELECT tt.assert((SELECT count(*) FROM core.persons WHERE phone_e164 = '+249911111111' AND status = 'ACTIVE') = 1 AND (SELECT count(*) FROM core.persons WHERE phone_e164 = '+249911111111') = 2, 'PC-02q the phone of a merged person may be taken by a new ACTIVE person; the merged row keeps it for history');
SELECT tt.assert(core.find_person_by_phone('+249911111111') <> :'P2', 'PC-02r find_person_by_phone never returns a MERGED person');
ROLLBACK;

-- ================================================================ PC-03 the merge cannot be faked or undone by direct statements
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'P1', :'A', 'Amal'), (:'P2', :'A', 'Amal A.'), (:'P3', :'A', 'Third');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET status = 'MERGED', merged_into = %L WHERE id = %L$q$, :'P1', :'P2'), '23000', 'PC-03a marking a person MERGED without a merge record is refused');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.persons (tenant_id, display_name, status, merged_into) VALUES (%L, 'born merged', 'MERGED', %L)$q$, :'A', :'P1'), '23000', 'PC-03b a person cannot be created MERGED');
-- a merge record alone (the person left ACTIVE) passes the row guard but cannot be committed: the deferred trigger refuses it
INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (:'A', :'P1', :'P2', :'OWN1', 'record without the state change');
SELECT tt.expect_sqlstate('SET CONSTRAINTS ALL IMMEDIATE', '23000', 'PC-03c a merge record whose person is not MERGED is refused at commit time (deferred constraint trigger)');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name, phone_e164) VALUES (:'P1', :'A', 'Amal', :'PHONE'), (:'P2', :'A', 'Amal A.', '+249911111111');
SELECT core.merge_persons(:'P1', :'P2', :'OWN1', 'consistent merge');
SET CONSTRAINTS ALL IMMEDIATE;
SELECT tt.assert(true, 'PC-03d (control) a merge made by merge_persons passes the deferred consistency check');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE id = %L$q$, :'P2'), '23000', 'PC-03e a merged person cannot be reactivated (reversal is a separate audited action that does not exist yet)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET display_name = 'renamed' WHERE id = %L$q$, :'P2'), '23000', 'PC-03f a merged person cannot be edited');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET merged_into = %L WHERE id = %L$q$, :'P1', :'P1'), '23514', 'PC-03g the survivor cannot be pointed at itself (status and merged_into must agree)');
UPDATE core.persons SET display_name = 'Amal Ahmed', email = 'amal@example.test' WHERE id = :'P1';
SELECT tt.assert((SELECT display_name FROM core.persons WHERE id = :'P1') = 'Amal Ahmed', 'PC-03h an ACTIVE person can still be edited');
ROLLBACK;

BEGIN;
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'P1', :'A', 'Amal');
UPDATE core.persons SET updated_at = '2000-01-01' WHERE id = :'P1';
SELECT tt.assert((SELECT updated_at > '2001-01-01' FROM core.persons WHERE id = :'P1'), 'PC-03i persons_touch overwrites updated_at on UPDATE (superuser, so grants do not mask the trigger)');
ROLLBACK;

-- ================================================================ PC-04 append-only, no delete, platform operator has no access
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'P1', :'A', 'Amal'), (:'P2', :'A', 'Amal A.');
SELECT core.merge_persons(:'P1', :'P2', :'OWN1', 'to test immutability');
INSERT INTO core.consent_records (id, tenant_id, person_id, purpose, decision, recorded_by) VALUES ('00000000-0000-7000-8000-0000000c0ec1', :'A', :'P1', 'marketing_messages', 'GRANTED', :'OWN1');
SELECT tt.expect_sqlstate($q$UPDATE core.person_merges SET reason = 'edited reason'$q$, '42501', 'PC-04a the runtime cannot update a merge record (no privilege)');
SELECT tt.expect_sqlstate($q$DELETE FROM core.person_merges$q$, '42501', 'PC-04b the runtime cannot delete a merge record');
SELECT tt.expect_sqlstate($q$UPDATE core.consent_records SET decision = 'WITHDRAWN'$q$, '42501', 'PC-04c the runtime cannot update a consent record');
SELECT tt.expect_sqlstate($q$DELETE FROM core.consent_records$q$, '42501', 'PC-04d the runtime cannot delete a consent record');
SELECT tt.expect_sqlstate($q$DELETE FROM core.persons$q$, '42501', 'PC-04e the runtime cannot delete a person');
SELECT tt.expect_sqlstate(format($q$UPDATE core.persons SET tenant_id = %L WHERE id = %L$q$, :'B', :'P1'), '42501', 'PC-04f the runtime cannot move a person to another tenant (no column privilege)');
RESET ROLE;
SELECT tt.expect_error($q$UPDATE core.person_merges SET reason = 'edited by owner'$q$, 'PC-04g even the table owner path is stopped: person_merges is append-only (trigger)');
SELECT tt.expect_error($q$DELETE FROM core.consent_records$q$, 'PC-04h even the table owner path is stopped: consent_records is append-only (trigger)');
SELECT tt.expect_error(format($q$UPDATE core.persons SET tenant_id = %L WHERE id = %L$q$, :'B', :'P1'), 'PC-04i the tenant of a person is immutable (trigger), also for a superuser');
ROLLBACK;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.persons$q$, '42501', 'PC-04j the platform operator cannot read persons');
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.person_merges$q$, '42501', 'PC-04k the platform operator cannot read merge records');
SELECT tt.expect_sqlstate($q$SELECT count(*) FROM core.consent_records$q$, '42501', 'PC-04l the platform operator cannot read consent records');
ROLLBACK;
SELECT tt.assert(NOT has_table_privilege('public', 'core.persons', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.persons', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.persons', 'TRUNCATE') AND NOT has_table_privilege('app_runtime', 'core.person_merges', 'UPDATE') AND NOT has_table_privilege('app_runtime', 'core.consent_records', 'UPDATE') AND NOT has_table_privilege('platform_admin', 'core.persons', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.person_merges', 'SELECT') AND NOT has_table_privilege('platform_admin', 'core.consent_records', 'SELECT'), 'PC-04m table privileges: nothing to PUBLIC or platform_admin; the runtime cannot delete, truncate or update the append-only tables');
SELECT tt.assert(has_column_privilege('app_runtime', 'core.persons', 'status', 'UPDATE') AND has_column_privilege('app_runtime', 'core.persons', 'display_name', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.persons', 'tenant_id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.persons', 'id', 'UPDATE') AND NOT has_column_privilege('app_runtime', 'core.persons', 'created_at', 'UPDATE'), 'PC-04n the runtime may update only display_name, phone_e164, email, status and merged_into of a person');
SELECT tt.assert((SELECT bool_and(relrowsecurity AND relforcerowsecurity) FROM pg_class WHERE oid IN ('core.persons'::regclass, 'core.person_merges'::regclass, 'core.consent_records'::regclass)) AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('persons','person_merges','consent_records') AND policyname = 'tenant_isolation') = 3 AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('persons','person_merges','consent_records')) = 3, 'PC-04o RLS is enabled and forced on the three tables, with the tenant_isolation policy only');
SELECT tt.assert((SELECT bool_and(has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE') AND NOT has_function_privilege('platform_admin', f, 'EXECUTE')) FROM unnest(ARRAY['core.normalize_phone_e164(text)', 'core.find_person_by_phone(text)', 'core.merge_persons(uuid,uuid,uuid,text)', 'core.has_consent(uuid,text)']) f), 'PC-04p the four public functions are executable by the runtime only');
SELECT tt.assert((SELECT bool_and(NOT has_function_privilege('app_runtime', f, 'EXECUTE') AND NOT has_function_privilege('public', f, 'EXECUTE')) FROM unnest(ARRAY['core.persons_guard()', 'core.person_merges_guard()', 'core.person_merges_consistency()', 'core.consent_records_guard()']) f), 'PC-04q the guard functions cannot be called directly by the runtime or PUBLIC');

-- ================================================================ PC-05 consent: per person and purpose, latest decision wins, deny by default
BEGIN; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
INSERT INTO core.persons (id, tenant_id, display_name) VALUES (:'P1', :'A', 'Amal'), (:'P2', :'A', 'Other'), (:'P3', :'A', 'Merged away');
SELECT tt.assert(NOT core.has_consent(:'P1', 'marketing_messages') AND NOT core.has_consent(NULL, 'marketing_messages') AND NOT core.has_consent(:'P1', NULL), 'PC-05a with no decision recorded there is no consent (deny by default), and NULL input is no consent');
INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by) VALUES (:'A', :'P1', 'marketing_messages', 'GRANTED', '2026-12-01 10:00+00', :'OWN1');
SELECT tt.assert(core.has_consent(:'P1', 'marketing_messages'), 'PC-05b a granted consent applies');
SELECT tt.assert(NOT core.has_consent(:'P1', 'photo_use') AND NOT core.has_consent(:'P2', 'marketing_messages'), 'PC-05c consent is per purpose and per person: another purpose and another person are not covered');
INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by, evidence) VALUES (:'A', :'P1', 'marketing_messages', 'WITHDRAWN', '2026-12-01 11:00+00', :'OWN1', 'told the front desk');
SELECT tt.assert(NOT core.has_consent(:'P1', 'marketing_messages'), 'PC-05d a later withdrawal ends the consent');
INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by) VALUES (:'A', :'P1', 'marketing_messages', 'GRANTED', '2026-12-01 09:00+00', :'OWN1');
SELECT tt.assert(NOT core.has_consent(:'P1', 'marketing_messages'), 'PC-05e a record dated BEFORE the withdrawal does not override it (the latest decision by date wins)');
INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by) VALUES (:'A', :'P1', 'marketing_messages', 'GRANTED', '2026-12-01 12:00+00', :'MEM');
SELECT tt.assert(core.has_consent(:'P1', 'marketing_messages'), 'PC-05f a later grant, recorded by an active member user, applies again');
SELECT tt.assert((SELECT count(*) FROM core.consent_records WHERE person_id = :'P1') = 4, 'PC-05g the history keeps every decision (four rows)');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P1', :'INV'), '42501', 'PC-05h an INVITED user cannot record consent');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P1', :'LCK'), '42501', 'PC-05i a LOCKED user cannot record consent');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P1', :'DEL'), '42501', 'PC-05j a deleted user cannot record consent');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, '00000000-0000-7000-8000-0000000c0eff', 'photo_use', 'GRANTED', %L)$q$, :'A', :'OWN1'), '23000', 'PC-05k consent cannot be recorded for an unknown person');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P1', :'OWNB'), '42501', 'PC-05l a user of another tenant cannot record consent');
-- merging does not carry consent over
INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, decided_at, recorded_by) VALUES (:'A', :'P3', 'photo_use', 'GRANTED', '2026-12-01 10:00+00', :'OWN1');
SELECT tt.assert(core.has_consent(:'P3', 'photo_use'), 'PC-05m precondition: P3 consents to photo_use before the merge');
SELECT core.merge_persons(:'P1', :'P3', :'OWN1', 'consent must not be inherited');
SELECT tt.assert(NOT core.has_consent(:'P3', 'photo_use') AND NOT core.has_consent(:'P1', 'photo_use'), 'PC-05n after the merge the merged person answers false and the survivor does NOT inherit its consent');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P3', :'OWN1'), '23000', 'PC-05o consent cannot be recorded for a MERGED person');
-- tenant isolation
SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.consent_records) = 0 AND NOT core.has_consent(:'P1', 'marketing_messages'), 'PC-05p tenant B sees no consent record of tenant A and has_consent answers false for A''s person');
SELECT tt.expect_error(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'GRANTED', %L)$q$, :'A', :'P1', :'OWN1'), 'PC-05q tenant B context cannot write a consent record of tenant A');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$SELECT core.has_consent('00000000-0000-7000-8000-0000000c0e01', 'photo_use')$q$, '42501', 'PC-05r has_consent raises with no tenant context');
ROLLBACK;

-- ================================================================ PC-06 CHECK constraints, each named by the error (guards switched off in this block only, so the CHECK is what refuses)
BEGIN; SET LOCAL session_replication_role = replica;
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name) VALUES (%L, '   ')$q$, :'A'), 'persons_name_check', 'PC-06a persons_name_check: a blank name');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name) VALUES (%L, %L)$q$, :'A', repeat('x', 201)), 'persons_name_check', 'PC-06a2 persons_name_check: a name over 200 characters');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name, phone_e164) VALUES (%L, 'x', '0912345678')$q$, :'A'), 'persons_phone_check', 'PC-06b persons_phone_check: a phone that is not E.164');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name, email) VALUES (%L, 'x', 'Mixed@Case.test')$q$, :'A'), 'persons_email_check', 'PC-06c persons_email_check: an upper-case email');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name, status) VALUES (%L, 'x', 'DELETED')$q$, :'A'), 'persons_status_check', 'PC-06d persons_status_check: an unknown status');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name, status) VALUES (%L, 'x', 'MERGED')$q$, :'A'), 'persons_merged_into_check', 'PC-06e persons_merged_into_check: MERGED without a survivor');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (tenant_id, display_name, merged_into) VALUES (%L, 'x', %L)$q$, :'A', :'P1'), 'persons_merged_into_check', 'PC-06e2 persons_merged_into_check: ACTIVE with a survivor');
SELECT tt.expect_constraint(format($q$INSERT INTO core.persons (id, tenant_id, display_name, status, merged_into) VALUES (%L, %L, 'x', 'MERGED', %L)$q$, :'P1', :'A', :'P1'), 'persons_merged_into_check', 'PC-06e3 persons_merged_into_check: merged into itself');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (%L, %L, %L, %L, 'twice the same')$q$, :'A', :'P1', :'P1', :'OWN1'), 'person_merges_distinct_check', 'PC-06f person_merges_distinct_check: survivor and merged person are the same');
SELECT tt.expect_constraint(format($q$INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason) VALUES (%L, %L, %L, %L, ' a ')$q$, :'A', :'P1', :'P2', :'OWN1'), 'person_merges_reason_check', 'PC-06g person_merges_reason_check: a reason shorter than three characters');
SELECT tt.expect_constraint(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'Marketing', 'GRANTED', %L)$q$, :'A', :'P1', :'OWN1'), 'consent_records_purpose_check', 'PC-06h consent_records_purpose_check: a purpose that is not a lower-case code');
SELECT tt.expect_constraint(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by) VALUES (%L, %L, 'photo_use', 'MAYBE', %L)$q$, :'A', :'P1', :'OWN1'), 'consent_records_decision_check', 'PC-06i consent_records_decision_check: a decision other than GRANTED or WITHDRAWN');
SELECT tt.expect_constraint(format($q$INSERT INTO core.consent_records (tenant_id, person_id, purpose, decision, recorded_by, evidence) VALUES (%L, %L, 'photo_use', 'GRANTED', %L, '')$q$, :'A', :'P1', :'OWN1'), 'consent_records_evidence_check', 'PC-06j consent_records_evidence_check: an empty evidence text');
ROLLBACK;
