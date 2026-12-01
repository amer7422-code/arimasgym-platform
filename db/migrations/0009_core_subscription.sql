-- 0009_core_subscription.sql: Phase 1C dose 1C-3 (D02): plans, tenant subscription, entitlements, platform invoices.
-- Separation rule (ADR "TenantSubscription and PlatformInvoice live in D02 ... never appear in a tenant's ledger or reports",
-- doc F: "A tenant cannot read these through tenant APIs except its own plan status. Platform finance operations use platform_admin").
-- Therefore: the tenant runtime may READ only its own subscription (status, plan snapshot) and its own entitlement snapshot.
-- It has NO privilege at all on plans, plan contents, platform invoices or platform counters. Platform invoices have their own
-- gapless counter (core.platform_counters), not core.sequence_counters, and reference nothing of a tenant's finance.
-- Not in this dose: PlatformPayment and invoice lines (not in the 1C-3 row; the doc names PlatformPayment, so it is an open
-- point), platform tax configuration (invoices carry only tax_minor), automatic billing, enforcement of limits (the check
-- functions only answer; the application and later domains enforce), suspension side effects on the permission ceiling.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- plans (global catalogue, platform only)
CREATE TABLE core.plans (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  code           text NOT NULL UNIQUE,
  name_ar        text,
  name_en        text,
  billing_period text NOT NULL,
  price_minor    bigint NOT NULL,
  currency       char(3) NOT NULL,
  status         text NOT NULL DEFAULT 'ACTIVE',
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT plans_code_check CHECK (code ~ '^[a-z][a-z0-9_]{1,40}$'),
  CONSTRAINT plans_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT plans_billing_period_check CHECK (billing_period IN ('MONTHLY','ANNUAL')),
  CONSTRAINT plans_price_check CHECK (price_minor >= 0),
  CONSTRAINT plans_currency_check CHECK (currency ~ '^[A-Z]{3}$'),
  CONSTRAINT plans_status_check CHECK (status IN ('ACTIVE','RETIRED'))
);

-- what a plan includes: numeric limits or switches, keyed `domain.name` (later domains add their own keys)
CREATE TABLE core.plan_entitlements (
  plan_id         uuid NOT NULL REFERENCES core.plans(id),
  entitlement_key text NOT NULL,
  limit_value     bigint,
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, entitlement_key),
  CONSTRAINT plan_entitlements_key_check CHECK (entitlement_key ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),
  CONSTRAINT plan_entitlements_limit_check CHECK (limit_value IS NULL OR limit_value >= 0)
);

-- the permission ceiling a plan allows (copied into core.tenant_permissions by core.apply_subscription)
CREATE TABLE core.plan_permissions (
  plan_id         uuid NOT NULL REFERENCES core.plans(id),
  permission_code text NOT NULL REFERENCES core.permissions(code),
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, permission_code)
);

-- one gapless counter per platform document type; separate from the per-tenant counters
CREATE TABLE core.platform_counters (
  name       text PRIMARY KEY,
  last_value bigint NOT NULL DEFAULT 0,
  CONSTRAINT platform_counters_value_check CHECK (last_value >= 0)
);
INSERT INTO core.platform_counters (name) VALUES ('platform_invoice');

-- ---------------------------------------------------------------- tenant_subscriptions
CREATE TABLE core.tenant_subscriptions (
  id                   uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id            uuid NOT NULL REFERENCES core.tenants(id),
  plan_id              uuid NOT NULL REFERENCES core.plans(id),
  plan_code            text NOT NULL,
  plan_name_ar         text,
  plan_name_en         text,
  status               text NOT NULL DEFAULT 'TRIALING',
  current_period_start timestamptz NOT NULL,
  current_period_end   timestamptz NOT NULL,
  cancelled_at         timestamptz,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  CONSTRAINT tenant_subscriptions_status_check CHECK (status IN ('TRIALING','ACTIVE','PAST_DUE','SUSPENDED','CANCELLED')),
  CONSTRAINT tenant_subscriptions_period_check CHECK (current_period_end > current_period_start),
  CONSTRAINT tenant_subscriptions_cancelled_check CHECK ((status = 'CANCELLED') = (cancelled_at IS NOT NULL))
);
-- a tenant has at most one live (not cancelled) subscription
CREATE UNIQUE INDEX tenant_subscriptions_live_uq ON core.tenant_subscriptions (tenant_id) WHERE status <> 'CANCELLED';

-- the tenant's own entitlement snapshot, written by the platform when it applies a subscription
CREATE TABLE core.tenant_entitlements (
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  subscription_id uuid NOT NULL,
  entitlement_key text NOT NULL,
  limit_value     bigint,
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, subscription_id, entitlement_key),
  FOREIGN KEY (tenant_id, subscription_id) REFERENCES core.tenant_subscriptions (tenant_id, id),
  CONSTRAINT tenant_entitlements_key_check CHECK (entitlement_key ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),
  CONSTRAINT tenant_entitlements_limit_check CHECK (limit_value IS NULL OR limit_value >= 0)
);

-- ---------------------------------------------------------------- platform_invoices (the platform bills the tenant; never in tenant finance)
CREATE TABLE core.platform_invoices (
  id              uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  subscription_id uuid NOT NULL,
  invoice_number  text UNIQUE,
  status          text NOT NULL DEFAULT 'DRAFT',
  currency        char(3) NOT NULL,
  subtotal_minor  bigint NOT NULL,
  tax_minor       bigint NOT NULL DEFAULT 0,
  total_minor     bigint NOT NULL,
  period_start    timestamptz NOT NULL,
  period_end      timestamptz NOT NULL,
  issued_at       timestamptz,
  due_at          timestamptz,
  paid_at         timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, subscription_id) REFERENCES core.tenant_subscriptions (tenant_id, id),
  CONSTRAINT platform_invoices_status_check CHECK (status IN ('DRAFT','ISSUED','PAID','VOID')),
  CONSTRAINT platform_invoices_currency_check CHECK (currency ~ '^[A-Z]{3}$'),
  CONSTRAINT platform_invoices_amounts_check CHECK (subtotal_minor >= 0 AND tax_minor >= 0 AND total_minor >= 0),
  CONSTRAINT platform_invoices_total_check CHECK (total_minor = subtotal_minor + tax_minor),
  CONSTRAINT platform_invoices_period_check CHECK (period_end > period_start),
  CONSTRAINT platform_invoices_number_check CHECK (invoice_number IS NULL OR invoice_number ~ '^PI-[0-9]{8}$'),
  CONSTRAINT platform_invoices_number_status_check CHECK ((status = 'DRAFT') = (invoice_number IS NULL)),
  CONSTRAINT platform_invoices_issued_check CHECK ((status = 'DRAFT') = (issued_at IS NULL)),
  CONSTRAINT platform_invoices_paid_check CHECK ((status = 'PAID') = (paid_at IS NOT NULL))
);
CREATE INDEX platform_invoices_subscription_idx ON core.platform_invoices (tenant_id, subscription_id);

-- ---------------------------------------------------------------- guards
-- plans: what a plan costs and how it bills never changes (a new price is a new plan); names and status may
CREATE FUNCTION core.plans_immutable() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.code <> OLD.code OR NEW.billing_period <> OLD.billing_period OR NEW.price_minor <> OLD.price_minor OR NEW.currency <> OLD.currency THEN
    RAISE EXCEPTION 'code, billing period, price and currency of a plan cannot change; create a new plan' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- subscriptions: snapshot of the plan at creation, a retired plan cannot be subscribed, a fixed status machine, cancelled is final
CREATE FUNCTION core.tenant_subscriptions_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  p core.plans%ROWTYPE;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT * INTO p FROM core.plans WHERE id = NEW.plan_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'plan not found' USING ERRCODE = 'foreign_key_violation';
    END IF;
    IF p.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a retired plan cannot be subscribed' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.status NOT IN ('TRIALING','ACTIVE') THEN
      RAISE EXCEPTION 'a subscription starts TRIALING or ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.plan_code := p.code;
    NEW.plan_name_ar := p.name_ar;
    NEW.plan_name_en := p.name_en;
    RETURN NEW;
  END IF;
  IF OLD.status = 'CANCELLED' THEN
    RAISE EXCEPTION 'a cancelled subscription is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.plan_id <> OLD.plan_id OR NEW.plan_code <> OLD.plan_code OR NEW.plan_name_ar IS DISTINCT FROM OLD.plan_name_ar OR NEW.plan_name_en IS DISTINCT FROM OLD.plan_name_en THEN
    RAISE EXCEPTION 'the plan of a subscription cannot change; cancel it and create a new one' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status <> OLD.status THEN
    IF NOT ( (OLD.status = 'TRIALING' AND NEW.status IN ('ACTIVE','CANCELLED'))
          OR (OLD.status = 'ACTIVE'   AND NEW.status IN ('PAST_DUE','SUSPENDED','CANCELLED'))
          OR (OLD.status = 'PAST_DUE' AND NEW.status IN ('ACTIVE','SUSPENDED','CANCELLED'))
          OR (OLD.status = 'SUSPENDED' AND NEW.status IN ('ACTIVE','CANCELLED')) ) THEN
      RAISE EXCEPTION 'transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.status = 'CANCELLED' AND NEW.cancelled_at IS NULL THEN
      NEW.cancelled_at := now();
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- platform invoices: currency follows the plan, DRAFT -> ISSUED -> PAID | VOID, frozen once issued, only drafts are deleted
CREATE FUNCTION core.platform_invoices_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_currency char(3);
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT p.currency INTO v_currency FROM core.tenant_subscriptions ts JOIN core.plans p ON p.id = ts.plan_id
     WHERE ts.tenant_id = NEW.tenant_id AND ts.id = NEW.subscription_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'subscription not found in this tenant' USING ERRCODE = 'foreign_key_violation';
    END IF;
    IF NEW.status <> 'DRAFT' THEN
      RAISE EXCEPTION 'a platform invoice is created DRAFT' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.currency <> v_currency THEN
      RAISE EXCEPTION 'the invoice currency must be the plan currency (%)', v_currency USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.subscription_id <> OLD.subscription_id OR NEW.currency <> OLD.currency OR NEW.period_start <> OLD.period_start OR NEW.period_end <> OLD.period_end THEN
    RAISE EXCEPTION 'subscription, currency and period of an invoice cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status <> 'DRAFT' AND (NEW.invoice_number IS DISTINCT FROM OLD.invoice_number OR NEW.subtotal_minor <> OLD.subtotal_minor OR NEW.tax_minor <> OLD.tax_minor
       OR NEW.total_minor <> OLD.total_minor OR NEW.issued_at IS DISTINCT FROM OLD.issued_at OR NEW.due_at IS DISTINCT FROM OLD.due_at) THEN
    RAISE EXCEPTION 'an issued invoice is frozen' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = OLD.status THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'DRAFT' AND NEW.status = 'ISSUED' THEN
    IF NEW.subtotal_minor <> OLD.subtotal_minor OR NEW.tax_minor <> OLD.tax_minor OR NEW.total_minor <> OLD.total_minor THEN
      RAISE EXCEPTION 'amounts cannot change while issuing' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.issued_at IS NULL THEN
      NEW.issued_at := now();
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'ISSUED' AND NEW.status = 'PAID' THEN
    IF NEW.paid_at IS NULL THEN
      NEW.paid_at := now();
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'ISSUED' AND NEW.status = 'VOID' THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
END $$;

CREATE FUNCTION core.platform_invoices_delete_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status <> 'DRAFT' THEN
    RAISE EXCEPTION 'only a DRAFT platform invoice can be deleted' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN OLD;
END $$;

CREATE TRIGGER plans_touch BEFORE UPDATE ON core.plans FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER tenant_subscriptions_touch BEFORE UPDATE ON core.tenant_subscriptions FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER platform_invoices_touch BEFORE UPDATE ON core.platform_invoices FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER tenant_subscriptions_tenant_immutable BEFORE UPDATE ON core.tenant_subscriptions FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER tenant_entitlements_tenant_immutable BEFORE UPDATE ON core.tenant_entitlements FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER platform_invoices_tenant_immutable BEFORE UPDATE ON core.platform_invoices FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER plans_immutable_fields BEFORE UPDATE ON core.plans FOR EACH ROW EXECUTE FUNCTION core.plans_immutable();
CREATE TRIGGER tenant_subscriptions_guard BEFORE INSERT OR UPDATE ON core.tenant_subscriptions FOR EACH ROW EXECUTE FUNCTION core.tenant_subscriptions_guard();
CREATE TRIGGER platform_invoices_guard BEFORE INSERT OR UPDATE ON core.platform_invoices FOR EACH ROW EXECUTE FUNCTION core.platform_invoices_guard();
CREATE TRIGGER platform_invoices_delete_guard BEFORE DELETE ON core.platform_invoices FOR EACH ROW EXECUTE FUNCTION core.platform_invoices_delete_guard();

-- ---------------------------------------------------------------- RLS (tenant tables); the global tables carry no tenant data and no runtime privilege
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['tenant_subscriptions','tenant_entitlements','platform_invoices'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
    EXECUTE format('CREATE POLICY platform_admin_all ON core.%I FOR ALL TO platform_admin USING (true) WITH CHECK (true)', t);
  END LOOP;
END $$;
-- note: platform_invoices carries the framework's tenant policy, but app_runtime holds no privilege on it (see grants); the privilege is the wall

-- ---------------------------------------------------------------- functions
-- Entitlement questions for the current tenant. Live = TRIALING, ACTIVE or PAST_DUE (PAST_DUE is a grace state, the author's choice).
-- SECURITY INVOKER; a tenant context is required. entitlement_limit returns NULL both for "not entitled" and for "no numeric limit":
-- call has_entitlement first.
CREATE FUNCTION core.has_entitlement(p_key text) RETURNS boolean
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_key IS NULL THEN
    RETURN false;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM core.tenant_subscriptions ts
      JOIN core.tenant_entitlements te ON te.tenant_id = ts.tenant_id AND te.subscription_id = ts.id
     WHERE ts.tenant_id = v_tenant AND ts.status IN ('TRIALING','ACTIVE','PAST_DUE') AND te.entitlement_key = p_key
  ) INTO v_ok;
  RETURN v_ok;
END $$;

CREATE FUNCTION core.entitlement_limit(p_key text) RETURNS bigint
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_limit bigint;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_key IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT te.limit_value INTO v_limit
    FROM core.tenant_subscriptions ts
    JOIN core.tenant_entitlements te ON te.tenant_id = ts.tenant_id AND te.subscription_id = ts.id
   WHERE ts.tenant_id = v_tenant AND ts.status IN ('TRIALING','ACTIVE','PAST_DUE') AND te.entitlement_key = p_key;
  RETURN v_limit;
END $$;

-- The platform applies a subscription: the tenant's entitlement snapshot and its permission ceiling become exactly what the plan
-- says. Permissions removed from the ceiling disappear from every role (foreign key cascade of 1C-2). Only for TRIALING or ACTIVE.
CREATE FUNCTION core.apply_subscription(p_subscription uuid) RETURNS void
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  s core.tenant_subscriptions%ROWTYPE;
BEGIN
  SELECT * INTO s FROM core.tenant_subscriptions WHERE id = p_subscription FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'subscription not found' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF s.status NOT IN ('TRIALING','ACTIVE') THEN
    RAISE EXCEPTION 'only a TRIALING or ACTIVE subscription can be applied (this one is %)', s.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  DELETE FROM core.tenant_entitlements WHERE tenant_id = s.tenant_id AND subscription_id = s.id;
  INSERT INTO core.tenant_entitlements (tenant_id, subscription_id, entitlement_key, limit_value)
    SELECT s.tenant_id, s.id, pe.entitlement_key, pe.limit_value FROM core.plan_entitlements pe WHERE pe.plan_id = s.plan_id;
  DELETE FROM core.tenant_permissions tp
   WHERE tp.tenant_id = s.tenant_id
     AND NOT EXISTS (SELECT 1 FROM core.plan_permissions pp WHERE pp.plan_id = s.plan_id AND pp.permission_code = tp.permission_code);
  INSERT INTO core.tenant_permissions (tenant_id, permission_code)
    SELECT s.tenant_id, pp.permission_code FROM core.plan_permissions pp WHERE pp.plan_id = s.plan_id
    ON CONFLICT DO NOTHING;
END $$;

-- next number of a platform counter (gapless: the row lock serialises callers and a rollback gives the number back)
CREATE FUNCTION core.next_platform_number(p_name text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
  v bigint;
BEGIN
  UPDATE core.platform_counters SET last_value = last_value + 1 WHERE name = p_name RETURNING last_value INTO v;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown platform counter %', p_name USING ERRCODE = 'foreign_key_violation';
  END IF;
  RETURN v;
END $$;

-- issue a DRAFT invoice: takes the next PI-nnnnnnnn number. Limit: platform_admin holds UPDATE on invoice_number, so nothing in the
-- database stops it from writing a number by hand (the unique index stops duplicates, not gaps).
CREATE FUNCTION core.issue_platform_invoice(p_invoice uuid) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  i core.platform_invoices%ROWTYPE;
  v_number text;
BEGIN
  SELECT * INTO i FROM core.platform_invoices WHERE id = p_invoice FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invoice not found' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF i.status <> 'DRAFT' THEN
    RAISE EXCEPTION 'only a DRAFT invoice can be issued (this one is %)', i.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  v_number := 'PI-' || lpad(core.next_platform_number('platform_invoice')::text, 8, '0');
  UPDATE core.platform_invoices SET status = 'ISSUED', invoice_number = v_number WHERE id = p_invoice;
  RETURN v_number;
END $$;

-- ---------------------------------------------------------------- grants (nothing to PUBLIC)
REVOKE ALL ON core.plans, core.plan_entitlements, core.plan_permissions, core.platform_counters, core.tenant_subscriptions, core.tenant_entitlements, core.platform_invoices FROM PUBLIC;
-- the tenant runtime: read-only on its own subscription and entitlement snapshot, nothing else of D02
GRANT SELECT ON core.tenant_subscriptions, core.tenant_entitlements TO app_runtime;
-- the platform operator
GRANT SELECT, INSERT, UPDATE ON core.plans TO platform_admin;
GRANT SELECT, INSERT, DELETE ON core.plan_entitlements, core.plan_permissions TO platform_admin;
GRANT SELECT, UPDATE ON core.platform_counters TO platform_admin;
GRANT SELECT, INSERT, UPDATE ON core.tenant_subscriptions TO platform_admin;
GRANT SELECT, INSERT, DELETE ON core.tenant_entitlements TO platform_admin;
GRANT SELECT, INSERT, UPDATE, DELETE ON core.platform_invoices TO platform_admin;
REVOKE ALL ON FUNCTION core.has_entitlement(text), core.entitlement_limit(text), core.apply_subscription(uuid), core.next_platform_number(text), core.issue_platform_invoice(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.has_entitlement(text), core.entitlement_limit(text) TO app_runtime;
GRANT EXECUTE ON FUNCTION core.apply_subscription(uuid), core.next_platform_number(text), core.issue_platform_invoice(uuid) TO platform_admin;

RESET ROLE;
