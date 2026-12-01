-- 49_platform_subscription.sql: tests of migration 0009 (D02: plans, subscription, entitlements, platform invoices), dose 1C-3.
-- Separation rule: the tenant runtime reads only its own subscription and entitlement snapshot; plans, plan contents, platform
-- invoices and platform counters are invisible to it. Platform operations run as platform_admin. Every block rolls back.
-- Uses the committed fixtures of 48_authorization.sql (tenants A and B). Test ids SB-*.
\set ON_ERROR_STOP on
\set A '00000000-0000-7000-8000-00000000000a'
\set B '00000000-0000-7000-8000-00000000000b'
\set P1 '00000000-0000-7000-8000-0000000d0001'
\set P2 '00000000-0000-7000-8000-0000000d0002'
\set P3 '00000000-0000-7000-8000-0000000d0003'
\set SUBA '00000000-0000-7000-8000-0000000e0a01'
\set SUBB '00000000-0000-7000-8000-0000000e0b01'
\set SUBA2 '00000000-0000-7000-8000-0000000e0a02'
\set INV1 '00000000-0000-7000-8000-0000000f1001'
\set INV2 '00000000-0000-7000-8000-0000000f1002'
\set INV3 '00000000-0000-7000-8000-0000000f1003'

-- ================================================================ SB-01 the runtime has no privilege on the platform side of D02
SELECT tt.assert(
  NOT has_table_privilege('app_runtime', 'core.plans', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.plan_entitlements', 'SELECT')
  AND NOT has_table_privilege('app_runtime', 'core.plan_permissions', 'SELECT') AND NOT has_table_privilege('app_runtime', 'core.platform_counters', 'SELECT')
  AND NOT has_table_privilege('app_runtime', 'core.platform_invoices', 'SELECT'),
  'SB-01a app_runtime holds no privilege on plans, plan contents, platform counters or platform invoices');
SELECT tt.assert(
  has_table_privilege('app_runtime', 'core.tenant_subscriptions', 'SELECT') AND has_table_privilege('app_runtime', 'core.tenant_entitlements', 'SELECT')
  AND NOT has_table_privilege('app_runtime', 'core.tenant_subscriptions', 'INSERT') AND NOT has_table_privilege('app_runtime', 'core.tenant_subscriptions', 'UPDATE')
  AND NOT has_table_privilege('app_runtime', 'core.tenant_subscriptions', 'DELETE') AND NOT has_table_privilege('app_runtime', 'core.tenant_entitlements', 'INSERT'),
  'SB-01b app_runtime may only READ its subscription and entitlement snapshot');
SELECT tt.assert(
  NOT has_table_privilege('public', 'core.plans', 'SELECT') AND NOT has_table_privilege('public', 'core.platform_invoices', 'SELECT') AND NOT has_table_privilege('public', 'core.tenant_subscriptions', 'SELECT'),
  'SB-01c nothing is granted to PUBLIC');
SELECT tt.assert(
  NOT has_table_privilege('platform_admin', 'core.platform_counters', 'INSERT') AND NOT has_table_privilege('platform_admin', 'core.platform_counters', 'DELETE')
  AND NOT has_table_privilege('platform_admin', 'core.plans', 'DELETE') AND NOT has_table_privilege('platform_admin', 'core.tenant_subscriptions', 'DELETE'),
  'SB-01d platform_admin cannot create or delete counters, delete plans or delete subscriptions');
SELECT tt.assert(
  has_function_privilege('app_runtime', 'core.has_entitlement(text)', 'EXECUTE') AND has_function_privilege('app_runtime', 'core.entitlement_limit(text)', 'EXECUTE')
  AND NOT has_function_privilege('app_runtime', 'core.apply_subscription(uuid)', 'EXECUTE') AND NOT has_function_privilege('app_runtime', 'core.issue_platform_invoice(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('app_runtime', 'core.next_platform_number(text)', 'EXECUTE') AND NOT has_function_privilege('public', 'core.apply_subscription(uuid)', 'EXECUTE')
  AND has_function_privilege('platform_admin', 'core.apply_subscription(uuid)', 'EXECUTE') AND has_function_privilege('platform_admin', 'core.issue_platform_invoice(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('platform_admin', 'core.has_entitlement(text)', 'EXECUTE'),
  'SB-01e execute rights: the runtime asks (has_entitlement, entitlement_limit); only the platform applies and issues');

-- ================================================================ SB-02 plans: shape, immutability of price, retirement
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'Starter', 'MONTHLY', 100000, 'SDG');
SELECT tt.assert((SELECT count(*) FROM core.plans WHERE id = :'P1') = 1, 'SB-02a platform_admin creates a plan');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('Bad Code', 'x', 'MONTHLY', 1, 'SDG')$q$, '23514', 'SB-02b plan code must be lower snake case');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, billing_period, price_minor, currency) VALUES ('noname', 'MONTHLY', 1, 'SDG')$q$, '23514', 'SB-02c a plan needs an Arabic or an English name');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('weekly', 'x', 'WEEKLY', 1, 'SDG')$q$, '23514', 'SB-02d billing period is MONTHLY or ANNUAL');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('neg', 'x', 'MONTHLY', -1, 'SDG')$q$, '23514', 'SB-02e price cannot be negative');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('cur', 'x', 'MONTHLY', 1, 'sdg')$q$, '23514', 'SB-02f currency is three capital letters');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('starter', 'dup', 'MONTHLY', 1, 'SDG')$q$, '23505', 'SB-02g plan code is unique');
SELECT tt.expect_sqlstate(format($q$UPDATE core.plans SET price_minor = 1 WHERE id = %L$q$, :'P1'), '23000', 'SB-02h the price of a plan cannot change');
SELECT tt.expect_sqlstate(format($q$UPDATE core.plans SET code = 'renamed' WHERE id = %L$q$, :'P1'), '23000', 'SB-02i the code of a plan cannot change');
SELECT tt.expect_sqlstate(format($q$UPDATE core.plans SET billing_period = 'ANNUAL' WHERE id = %L$q$, :'P1'), '23000', 'SB-02j the billing period of a plan cannot change');
SELECT tt.expect_sqlstate(format($q$UPDATE core.plans SET currency = 'USD' WHERE id = %L$q$, :'P1'), '23000', 'SB-02k the currency of a plan cannot change');
UPDATE core.plans SET name_en = 'Starter plus', status = 'RETIRED' WHERE id = :'P1';
SELECT tt.assert((SELECT name_en || '/' || status FROM core.plans WHERE id = :'P1') = 'Starter plus/RETIRED', 'SB-02l positive control: name and status of a plan may change');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, current_period_start, current_period_end) VALUES (%L, %L, now(), now() + interval '30 days')$q$, :'A', :'P1'), '23000', 'SB-02m a retired plan cannot be subscribed');
SELECT tt.expect_error($q$DELETE FROM core.plans$q$, 'SB-02n platform_admin cannot delete plans');
ROLLBACK;

-- ================================================================ SB-03 subscriptions: snapshot, one live per tenant, status machine
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_ar, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'الأساسية', 'Starter', 'MONTHLY', 100000, 'SDG'), (:'P2', 'pro', 'المتقدمة', 'Pro', 'ANNUAL', 1000000, 'SDG');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days');
SELECT tt.assert((SELECT plan_code || '/' || plan_name_en || '/' || plan_name_ar || '/' || status FROM core.tenant_subscriptions WHERE id = :'SUBA') = 'starter/Starter/الأساسية/TRIALING', 'SB-03a the subscription takes a snapshot of the plan and starts TRIALING');
UPDATE core.plans SET name_en = 'Renamed', name_ar = 'اسم جديد' WHERE id = :'P1';
SELECT tt.assert((SELECT plan_name_en FROM core.tenant_subscriptions WHERE id = :'SUBA') = 'Starter', 'SB-03b renaming the plan later does not touch the snapshot');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, current_period_start, current_period_end) VALUES (%L, %L, now(), now() + interval '30 days')$q$, :'A', :'P1'), '23505', 'SB-03c a tenant has one live subscription at most');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, status, current_period_start, current_period_end) VALUES (%L, %L, 'SUSPENDED', now(), now() + interval '30 days')$q$, :'B', :'P1'), '23000', 'SB-03d a subscription starts TRIALING or ACTIVE only');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, current_period_start, current_period_end) VALUES (%L, %L, now(), now() - interval '1 day')$q$, :'B', :'P1'), '23514', 'SB-03e the period must end after it starts');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, current_period_start, current_period_end) VALUES (%L, '00000000-0000-7000-8000-0000000dffff', now(), now() + interval '1 day')$q$, :'B'), '23503', 'SB-03f the plan must exist');
SELECT tt.expect_sqlstate(format($q$UPDATE core.tenant_subscriptions SET status = 'PAST_DUE' WHERE id = %L$q$, :'SUBA'), '23000', 'SB-03g TRIALING cannot go straight to PAST_DUE');
UPDATE core.tenant_subscriptions SET status = 'ACTIVE' WHERE id = :'SUBA';
UPDATE core.tenant_subscriptions SET status = 'PAST_DUE' WHERE id = :'SUBA';
UPDATE core.tenant_subscriptions SET status = 'SUSPENDED' WHERE id = :'SUBA';
UPDATE core.tenant_subscriptions SET status = 'ACTIVE' WHERE id = :'SUBA';
SELECT tt.assert((SELECT status FROM core.tenant_subscriptions WHERE id = :'SUBA') = 'ACTIVE', 'SB-03h positive control: TRIALING > ACTIVE > PAST_DUE > SUSPENDED > ACTIVE walks the machine');
SELECT tt.expect_sqlstate(format($q$UPDATE core.tenant_subscriptions SET status = 'TRIALING' WHERE id = %L$q$, :'SUBA'), '23000', 'SB-03i nothing goes back to TRIALING');
SELECT tt.expect_sqlstate(format($q$UPDATE core.tenant_subscriptions SET plan_id = %L WHERE id = %L$q$, :'P2', :'SUBA'), '23000', 'SB-03j the plan of a subscription cannot change (cancel and create a new one)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.tenant_subscriptions SET plan_code = 'other' WHERE id = %L$q$, :'SUBA'), '23000', 'SB-03k the plan snapshot cannot be edited');
SELECT tt.expect_error(format($q$UPDATE core.tenant_subscriptions SET tenant_id = %L WHERE id = %L$q$, :'B', :'SUBA'), 'SB-03l a subscription cannot move to another tenant');
UPDATE core.tenant_subscriptions SET status = 'CANCELLED' WHERE id = :'SUBA';
SELECT tt.assert((SELECT cancelled_at IS NOT NULL FROM core.tenant_subscriptions WHERE id = :'SUBA'), 'SB-03m cancelling stamps cancelled_at');
SELECT tt.expect_sqlstate(format($q$UPDATE core.tenant_subscriptions SET status = 'ACTIVE', cancelled_at = NULL WHERE id = %L$q$, :'SUBA'), '23000', 'SB-03n a cancelled subscription is final');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA2', :'A', :'P1', now(), now() + interval '30 days');
SELECT tt.assert((SELECT count(*) FROM core.tenant_subscriptions WHERE tenant_id = :'A') = 2, 'SB-03o positive control: after cancelling, the tenant may take a new subscription (history is kept)');
SELECT tt.expect_error($q$DELETE FROM core.tenant_subscriptions$q$, 'SB-03p subscriptions are never deleted');
ROLLBACK;

-- ================================================================ SB-04 apply_subscription: entitlement snapshot and the permission ceiling
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'Starter', 'MONTHLY', 100000, 'SDG'), (:'P2', 'pro', 'Pro', 'ANNUAL', 1000000, 'SDG');
INSERT INTO core.plan_entitlements (plan_id, entitlement_key, limit_value) VALUES (:'P1', 'members.max', 100), (:'P1', 'branches.max', 1), (:'P2', 'members.max', 1000), (:'P2', 'reports.advanced', NULL);
INSERT INTO core.plan_permissions (plan_id, permission_code) VALUES (:'P1', 'branch.read'), (:'P1', 'user.read');
INSERT INTO core.plan_permissions (plan_id, permission_code) SELECT :'P2', code FROM core.permissions;
SELECT tt.expect_sqlstate($q$INSERT INTO core.plan_entitlements (plan_id, entitlement_key) VALUES ('00000000-0000-7000-8000-0000000d0001', 'BadKey')$q$, '23514', 'SB-04a an entitlement key is domain.name in lower snake case');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plan_entitlements (plan_id, entitlement_key, limit_value) VALUES ('00000000-0000-7000-8000-0000000d0001', 'x.y', -5)$q$, '23514', 'SB-04b a limit cannot be negative');
SELECT tt.expect_sqlstate($q$INSERT INTO core.plan_permissions (plan_id, permission_code) VALUES ('00000000-0000-7000-8000-0000000d0001', 'no.such_code')$q$, '23503', 'SB-04c a plan can only include catalogue permissions');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days');
SELECT core.apply_subscription(:'SUBA');
SELECT tt.assert((SELECT count(*) FROM core.tenant_entitlements WHERE tenant_id = :'A' AND subscription_id = :'SUBA') = 2, 'SB-04d applying copies the plan entitlements to the tenant');
SELECT tt.assert((SELECT array_agg(permission_code ORDER BY permission_code) FROM core.tenant_permissions WHERE tenant_id = :'A') = ARRAY['branch.read','user.read'], 'SB-04e applying makes the tenant ceiling exactly what the plan says');
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.role_permissions rp WHERE rp.tenant_id = :'A' AND rp.permission_code NOT IN ('branch.read','user.read')), 'SB-04f permissions that left the ceiling disappear from every role of the tenant');
SELECT tt.assert((SELECT count(*) FROM core.tenant_permissions WHERE tenant_id = :'B') > 0, 'SB-04g another tenant keeps its ceiling');
SELECT core.apply_subscription(:'SUBA');
SELECT tt.assert((SELECT count(*) FROM core.tenant_entitlements WHERE tenant_id = :'A') = 2, 'SB-04h applying twice changes nothing (idempotent)');
UPDATE core.tenant_subscriptions SET status = 'ACTIVE' WHERE id = :'SUBA';
UPDATE core.tenant_subscriptions SET status = 'SUSPENDED' WHERE id = :'SUBA';
SELECT tt.expect_sqlstate(format($q$SELECT core.apply_subscription(%L)$q$, :'SUBA'), '23000', 'SB-04i a SUSPENDED subscription cannot be applied');
SELECT tt.expect_sqlstate(format($q$SELECT core.apply_subscription(%L)$q$, '00000000-0000-7000-8000-0000000effff'), '23503', 'SB-04j an unknown subscription is refused');
UPDATE core.tenant_subscriptions SET status = 'ACTIVE' WHERE id = :'SUBA';
SELECT tt.expect_error(format($q$DELETE FROM core.plan_entitlements WHERE plan_id = %L$q$, :'P2') || '; INSERT INTO core.tenant_entitlements (tenant_id, subscription_id, entitlement_key) VALUES (' || quote_literal(:'B') || ', ' || quote_literal(:'SUBA') || ', ''x.y'')', 'SB-04k an entitlement row cannot point at another tenant''s subscription');
ROLLBACK;

-- ================================================================ SB-05 the tenant side: isolation and entitlement questions
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'Starter', 'MONTHLY', 100000, 'SDG');
INSERT INTO core.plan_entitlements (plan_id, entitlement_key, limit_value) VALUES (:'P1', 'members.max', 100), (:'P1', 'reports.basic', NULL);
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days'), (:'SUBB', :'B', :'P1', now(), now() + interval '30 days');
SELECT core.apply_subscription(:'SUBA');
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert((SELECT count(*) FROM core.tenant_subscriptions) = 1 AND (SELECT id FROM core.tenant_subscriptions) = :'SUBA', 'SB-05a a tenant sees only its own subscription');
SELECT tt.assert((SELECT count(*) FROM core.tenant_entitlements) = 2, 'SB-05b a tenant sees its entitlement snapshot');
SELECT tt.assert(core.has_entitlement('members.max') AND core.has_entitlement('reports.basic') AND NOT core.has_entitlement('reports.advanced') AND NOT core.has_entitlement(NULL), 'SB-05c has_entitlement: true for the plan keys, false for others and for NULL');
SELECT tt.assert(core.entitlement_limit('members.max') = 100 AND core.entitlement_limit('reports.basic') IS NULL AND core.entitlement_limit('reports.advanced') IS NULL, 'SB-05d entitlement_limit returns the number, NULL for a switch or an absent key');
SELECT tt.expect_sqlstate($q$SELECT * FROM core.plans$q$, '42501', 'SB-05e the runtime cannot read plans');
SELECT tt.expect_sqlstate($q$SELECT * FROM core.platform_invoices$q$, '42501', 'SB-05f the runtime cannot read platform invoices');
SELECT tt.expect_sqlstate($q$UPDATE core.tenant_subscriptions SET status = 'ACTIVE'$q$, '42501', 'SB-05g the runtime cannot change its subscription');
SELECT tt.expect_sqlstate($q$INSERT INTO core.tenant_entitlements (tenant_id, subscription_id, entitlement_key, limit_value) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'x.y', 9999)$q$, '42501', 'SB-05h the runtime cannot grant itself an entitlement');
SELECT tt.expect_sqlstate($q$SELECT core.apply_subscription('00000000-0000-7000-8000-0000000e0a01')$q$, '42501', 'SB-05i the runtime cannot apply a subscription');
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'B');
SELECT tt.assert((SELECT count(*) FROM core.tenant_subscriptions) = 1 AND (SELECT id FROM core.tenant_subscriptions) = :'SUBB' AND (SELECT count(*) FROM core.tenant_entitlements) = 0, 'SB-05j tenant B sees its own subscription and none of A''s entitlements');
SELECT tt.assert(NOT core.has_entitlement('members.max') AND core.entitlement_limit('members.max') IS NULL, 'SB-05k a subscription that was never applied entitles nothing');
RESET ROLE; SET LOCAL ROLE platform_admin;
UPDATE core.tenant_subscriptions SET status = 'ACTIVE' WHERE id = :'SUBA';
UPDATE core.tenant_subscriptions SET status = 'PAST_DUE' WHERE id = :'SUBA';
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(core.has_entitlement('members.max'), 'SB-05l PAST_DUE still entitles (grace period; the author''s choice, confirm with the owner)');
RESET ROLE; SET LOCAL ROLE platform_admin;
UPDATE core.tenant_subscriptions SET status = 'SUSPENDED' WHERE id = :'SUBA';
RESET ROLE; SET LOCAL ROLE app_runtime; SELECT core.set_tenant(:'A');
SELECT tt.assert(NOT core.has_entitlement('members.max') AND core.entitlement_limit('members.max') IS NULL, 'SB-05m a SUSPENDED subscription entitles nothing');
ROLLBACK;
BEGIN; SET LOCAL ROLE app_runtime;
SELECT tt.expect_sqlstate($q$SELECT core.has_entitlement('members.max')$q$, '42501', 'SB-05n entitlement questions need a tenant context');
SELECT tt.expect_sqlstate($q$SELECT core.entitlement_limit('members.max')$q$, '42501', 'SB-05o entitlement limits need a tenant context');
ROLLBACK;

-- ================================================================ SB-06 platform invoices: separate numbering, state machine, frozen once issued
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'Starter', 'MONTHLY', 100000, 'SDG');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days');
INSERT INTO core.platform_invoices (id, tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end)
  VALUES (:'INV1', :'A', :'SUBA', 'SDG', 100000, 10000, 110000, now(), now() + interval '30 days');
SELECT tt.assert((SELECT status || '/' || coalesce(invoice_number, 'none') FROM core.platform_invoices WHERE id = :'INV1') = 'DRAFT/none', 'SB-06a an invoice is born DRAFT without a number');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end) VALUES (%L, %L, 'USD', 1, 0, 1, now(), now() + interval '1 day')$q$, :'A', :'SUBA'), '23000', 'SB-06b the invoice currency must be the plan currency');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end) VALUES (%L, %L, 'SDG', 100, 10, 999, now(), now() + interval '1 day')$q$, :'A', :'SUBA'), '23514', 'SB-06c total must equal subtotal plus tax');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end) VALUES (%L, %L, 'SDG', -1, 0, -1, now(), now() + interval '1 day')$q$, :'A', :'SUBA'), '23514', 'SB-06d amounts cannot be negative');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end) VALUES (%L, %L, 'SDG', 1, 0, 1, now(), now() - interval '1 day')$q$, :'A', :'SUBA'), '23514', 'SB-06e the invoice period must end after it starts');
SELECT tt.expect_sqlstate(format($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end) VALUES (%L, %L, 'SDG', 1, 0, 1, now(), now() + interval '1 day')$q$, :'B', :'SUBA'), '23503', 'SB-06f an invoice cannot reference another tenant''s subscription');
SELECT tt.expect_sqlstate(format($q$UPDATE core.platform_invoices SET status = 'PAID', paid_at = now() WHERE id = %L$q$, :'INV1'), '23000', 'SB-06g a DRAFT cannot jump to PAID (it must be issued first)');
SELECT tt.assert(core.issue_platform_invoice(:'INV1') = 'PI-00000001', 'SB-06h issuing takes the next platform number');
SELECT tt.assert((SELECT status || '/' || (issued_at IS NOT NULL)::text FROM core.platform_invoices WHERE id = :'INV1') = 'ISSUED/true', 'SB-06i issuing sets ISSUED and the issue time');
INSERT INTO core.platform_invoices (id, tenant_id, subscription_id, currency, subtotal_minor, total_minor, period_start, period_end) VALUES (:'INV2', :'A', :'SUBA', 'SDG', 5, 5, now(), now() + interval '1 day');
SELECT tt.assert(core.issue_platform_invoice(:'INV2') = 'PI-00000002', 'SB-06j the second invoice gets the next number, no gap');
SELECT tt.expect_sqlstate(format($q$SELECT core.issue_platform_invoice(%L)$q$, :'INV1'), '23000', 'SB-06k an invoice is issued only once');
SELECT tt.expect_sqlstate(format($q$UPDATE core.platform_invoices SET subtotal_minor = 1, total_minor = 11000 WHERE id = %L$q$, :'INV1'), '23000', 'SB-06l an issued invoice is frozen (amounts)');
SELECT tt.expect_sqlstate(format($q$UPDATE core.platform_invoices SET invoice_number = 'PI-00000099' WHERE id = %L$q$, :'INV1'), '23000', 'SB-06m an issued invoice keeps its number');
SELECT tt.expect_sqlstate(format($q$UPDATE core.platform_invoices SET currency = 'USD' WHERE id = %L$q$, :'INV1'), '23000', 'SB-06n the currency of an invoice cannot change');
SELECT tt.expect_sqlstate(format($q$DELETE FROM core.platform_invoices WHERE id = %L$q$, :'INV1'), '23000', 'SB-06o an issued invoice is not deleted');
UPDATE core.platform_invoices SET status = 'PAID' WHERE id = :'INV1';
SELECT tt.assert((SELECT paid_at IS NOT NULL FROM core.platform_invoices WHERE id = :'INV1'), 'SB-06p ISSUED > PAID stamps paid_at');
SELECT tt.expect_sqlstate(format($q$UPDATE core.platform_invoices SET status = 'VOID', paid_at = NULL WHERE id = %L$q$, :'INV1'), '23000', 'SB-06q a PAID invoice cannot be voided');
UPDATE core.platform_invoices SET status = 'VOID' WHERE id = :'INV2';
SELECT tt.assert((SELECT status FROM core.platform_invoices WHERE id = :'INV2') = 'VOID' AND (SELECT invoice_number FROM core.platform_invoices WHERE id = :'INV2') = 'PI-00000002', 'SB-06r ISSUED > VOID keeps the number (a voided number is never reused)');
INSERT INTO core.platform_invoices (id, tenant_id, subscription_id, currency, subtotal_minor, total_minor, period_start, period_end) VALUES (:'INV3', :'A', :'SUBA', 'SDG', 7, 7, now(), now() + interval '1 day');
SELECT tt.assert(tt.rows_affected(format($q$DELETE FROM core.platform_invoices WHERE id = %L$q$, :'INV3')) = 1, 'SB-06s a DRAFT can be deleted');
SELECT tt.assert(core.next_platform_number('platform_invoice') = 3, 'SB-06t the counter sits at 3 inside this transaction');
SELECT tt.expect_sqlstate($q$SELECT core.next_platform_number('no_such_counter')$q$, '23503', 'SB-06u an unknown counter is refused');
ROLLBACK;

-- ================================================================ SB-07 gapless: a rolled-back number is given back; platform numbers never touch the tenant counters
BEGIN; SET LOCAL ROLE platform_admin;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES (:'P1', 'starter', 'Starter', 'MONTHLY', 100000, 'SDG');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, current_period_start, current_period_end) VALUES (:'SUBA', :'A', :'P1', now(), now() + interval '30 days');
INSERT INTO core.platform_invoices (id, tenant_id, subscription_id, currency, subtotal_minor, total_minor, period_start, period_end) VALUES (:'INV1', :'A', :'SUBA', 'SDG', 5, 5, now(), now() + interval '1 day');
SELECT tt.assert(core.issue_platform_invoice(:'INV1') = 'PI-00000001', 'SB-07a first issue in a transaction that will roll back');
ROLLBACK;
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.assert((SELECT last_value FROM core.platform_counters WHERE name = 'platform_invoice') = 0, 'SB-07b after the rollback the counter is back at 0 (no gap)');
SELECT tt.assert(core.next_platform_number('platform_invoice') = 1, 'SB-07c the next caller gets number 1 again');
ROLLBACK;
SELECT tt.assert(NOT EXISTS (SELECT 1 FROM core.sequence_counters WHERE series ILIKE '%platform%'), 'SB-07d the platform counter lives in its own table; the tenant counters hold nothing of it');

-- ================================================================ SB-08 platform_admin write limits on the platform tables
BEGIN; SET LOCAL ROLE platform_admin;
SELECT tt.expect_sqlstate($q$INSERT INTO core.platform_counters (name) VALUES ('rogue')$q$, '42501', 'SB-08a platform_admin cannot create a counter');
SELECT tt.expect_sqlstate($q$DELETE FROM core.platform_counters$q$, '42501', 'SB-08b platform_admin cannot delete a counter');
SELECT tt.expect_sqlstate($q$UPDATE core.platform_counters SET last_value = -1$q$, '23514', 'SB-08c a counter cannot go negative');
ROLLBACK;

-- ================================================================ SB-09 every CHECK constraint of D02 fires on its own (named, as in 45_checks)
-- The guard triggers sit in front of some checks and would answer first; they are switched off for this block only
-- (session_replication_role = replica, superuser, rolled back) so each constraint is tested by name, not by accident.
BEGIN; SET LOCAL session_replication_role = replica;
INSERT INTO core.plans (id, code, name_en, billing_period, price_minor, currency) VALUES ('00000000-0000-7000-8000-0000000d0001', 'ckbase', 'Base', 'MONTHLY', 1, 'SDG');
INSERT INTO core.tenant_subscriptions (id, tenant_id, plan_id, plan_code, status, current_period_start, current_period_end)
  VALUES ('00000000-0000-7000-8000-0000000e0a01', '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000d0001', 'ckbase', 'ACTIVE', now(), now() + interval '1 day');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('Bad Code', 'x', 'MONTHLY', 1, 'SDG')$q$, 'plans_code_check', 'CK-plans_code_check plan code is lower snake case');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, billing_period, price_minor, currency) VALUES ('ck_noname', 'MONTHLY', 1, 'SDG')$q$, 'plans_name_check', 'CK-plans_name_check a plan needs a name');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('ck_period', 'x', 'WEEKLY', 1, 'SDG')$q$, 'plans_billing_period_check', 'CK-plans_billing_period_check MONTHLY or ANNUAL');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('ck_price', 'x', 'MONTHLY', -1, 'SDG')$q$, 'plans_price_check', 'CK-plans_price_check price not negative');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency) VALUES ('ck_cur', 'x', 'MONTHLY', 1, 'sdg')$q$, 'plans_currency_check', 'CK-plans_currency_check three capital letters');
SELECT tt.expect_constraint($q$INSERT INTO core.plans (code, name_en, billing_period, price_minor, currency, status) VALUES ('ck_status', 'x', 'MONTHLY', 1, 'SDG', 'GONE')$q$, 'plans_status_check', 'CK-plans_status_check ACTIVE or RETIRED');
SELECT tt.expect_constraint($q$INSERT INTO core.plan_entitlements (plan_id, entitlement_key) VALUES ('00000000-0000-7000-8000-0000000d0001', 'BadKey')$q$, 'plan_entitlements_key_check', 'CK-plan_entitlements_key_check key is domain.name');
SELECT tt.expect_constraint($q$INSERT INTO core.plan_entitlements (plan_id, entitlement_key, limit_value) VALUES ('00000000-0000-7000-8000-0000000d0001', 'x.y', -1)$q$, 'plan_entitlements_limit_check', 'CK-plan_entitlements_limit_check limit not negative');
SELECT tt.expect_constraint($q$UPDATE core.platform_counters SET last_value = -1 WHERE name = 'platform_invoice'$q$, 'platform_counters_value_check', 'CK-platform_counters_value_check counter not negative');
SELECT tt.expect_constraint($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, plan_code, status, current_period_start, current_period_end) VALUES ('00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d0001', 'ckbase', 'WEIRD', now(), now() + interval '1 day')$q$, 'tenant_subscriptions_status_check', 'CK-tenant_subscriptions_status_check five statuses');
SELECT tt.expect_constraint($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, plan_code, status, current_period_start, current_period_end) VALUES ('00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d0001', 'ckbase', 'ACTIVE', now(), now() - interval '1 day')$q$, 'tenant_subscriptions_period_check', 'CK-tenant_subscriptions_period_check period ends after it starts');
SELECT tt.expect_constraint($q$INSERT INTO core.tenant_subscriptions (tenant_id, plan_id, plan_code, status, current_period_start, current_period_end, cancelled_at) VALUES ('00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-0000000d0001', 'ckbase', 'ACTIVE', now(), now() + interval '1 day', now())$q$, 'tenant_subscriptions_cancelled_check', 'CK-tenant_subscriptions_cancelled_check cancelled_at only when CANCELLED');
SELECT tt.expect_constraint($q$INSERT INTO core.tenant_entitlements (tenant_id, subscription_id, entitlement_key) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'BadKey')$q$, 'tenant_entitlements_key_check', 'CK-tenant_entitlements_key_check key is domain.name');
SELECT tt.expect_constraint($q$INSERT INTO core.tenant_entitlements (tenant_id, subscription_id, entitlement_key, limit_value) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'x.y', -1)$q$, 'tenant_entitlements_limit_check', 'CK-tenant_entitlements_limit_check limit not negative');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'PI-00000001', 'SDG', -1, 0, -1, now(), now() + interval '1 day', now())$q$, 'platform_invoices_amounts_check', 'CK-platform_invoices_amounts_check amounts not negative');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'PI-00000001', 'sdg', 100, 0, 100, now(), now() + interval '1 day', now())$q$, 'platform_invoices_currency_check', 'CK-platform_invoices_currency_check three capital letters');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'DRAFT', 'SDG', 100, 0, 100, now(), now() + interval '1 day', now())$q$, 'platform_invoices_issued_check', 'CK-platform_invoices_issued_check issued_at only once issued');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'BAD', 'SDG', 100, 0, 100, now(), now() + interval '1 day', now())$q$, 'platform_invoices_number_check', 'CK-platform_invoices_number_check number shape PI-nnnnnnnn');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'SDG', 100, 0, 100, now(), now() + interval '1 day', now())$q$, 'platform_invoices_number_status_check', 'CK-platform_invoices_number_status_check only a DRAFT has no number');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at, paid_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'PI-00000001', 'SDG', 100, 0, 100, now(), now() + interval '1 day', now(), now())$q$, 'platform_invoices_paid_check', 'CK-platform_invoices_paid_check paid_at only when PAID');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'PI-00000001', 'SDG', 100, 0, 100, now(), now() - interval '1 day', now())$q$, 'platform_invoices_period_check', 'CK-platform_invoices_period_check period ends after it starts');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'WEIRD', 'PI-00000001', 'SDG', 100, 0, 100, now(), now() + interval '1 day', now())$q$, 'platform_invoices_status_check', 'CK-platform_invoices_status_check four statuses');
SELECT tt.expect_constraint($q$INSERT INTO core.platform_invoices (tenant_id, subscription_id, status, invoice_number, currency, subtotal_minor, tax_minor, total_minor, period_start, period_end, issued_at) VALUES ('00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-0000000e0a01', 'ISSUED', 'PI-00000001', 'SDG', 100, 10, 999, now(), now() + interval '1 day', now())$q$, 'platform_invoices_total_check', 'CK-platform_invoices_total_check total = subtotal + tax');
ROLLBACK;

-- ================================================================ SB-10 structure: RLS, triggers, index
SELECT tt.assert((SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND c.relname IN ('tenant_subscriptions','tenant_entitlements','platform_invoices') AND c.relrowsecurity AND c.relforcerowsecurity) = 3, 'SB-10a the three tenant tables of D02 have RLS enabled and forced');
SELECT tt.assert((SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND c.relname IN ('plans','plan_entitlements','plan_permissions','platform_counters') AND NOT c.relrowsecurity) = 4, 'SB-10b the four platform-only tables carry no tenant data and no RLS; the wall is the missing runtime privilege (SB-01a)');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND NOT t.tgisinternal AND t.tgname IN ('plans_touch','tenant_subscriptions_touch','platform_invoices_touch','plans_immutable_fields','tenant_subscriptions_guard','platform_invoices_guard','platform_invoices_delete_guard')) = 7, 'SB-10c the seven guard and touch triggers of D02 exist');
SELECT tt.assert((SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'core' AND NOT t.tgisinternal AND t.tgname LIKE '%\_tenant\_immutable' AND c.relname IN ('tenant_subscriptions','tenant_entitlements','platform_invoices')) = 3, 'SB-10d every tenant table of D02 has the tenant-immutable trigger');
SELECT tt.assert((SELECT count(*) FROM pg_policies WHERE schemaname = 'core' AND tablename IN ('tenant_subscriptions','tenant_entitlements','platform_invoices') AND policyname IN ('tenant_isolation','platform_admin_all')) = 6, 'SB-10e each tenant table of D02 has its tenant_isolation and platform_admin_all policies');
SELECT tt.assert((SELECT count(*) FROM pg_indexes WHERE schemaname = 'core' AND indexname = 'tenant_subscriptions_live_uq' AND indexdef LIKE '%UNIQUE%' AND indexdef LIKE '%CANCELLED%') = 1, 'SB-10f the one-live-subscription-per-tenant index exists and is partial');
