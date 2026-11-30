-- 0004_core_kernel.sql  (Phase 1B-6, 1B-7)  CC-01: platform kernel lives in D02 and ships in 1B.
-- Outbox, Inbox, Idempotency, Audit log, Event registry.
SET ROLE app_migrator;

-- ---------------------------------------------------------------------------------------------------------------
-- Outbox: written in the same transaction as the state change; a relay publishes (at-least-once).
CREATE TABLE core.outbox_messages (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),     -- = event_id
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  branch_id      uuid,
  aggregate_type text NOT NULL,
  aggregate_id   uuid NOT NULL,
  event_type     text NOT NULL CHECK (event_type ~ '^[a-z_]+\.[a-z_]+\.[a-z_]+$'),
  event_version  int  NOT NULL CHECK (event_version >= 1),
  payload        jsonb NOT NULL,
  correlation_id uuid,
  causation_id   uuid,
  occurred_at    timestamptz NOT NULL DEFAULT now(),
  available_at   timestamptz NOT NULL DEFAULT now(),
  published_at   timestamptz,
  attempts       int  NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  last_error     text,
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id)
);
CREATE INDEX outbox_pending_idx ON core.outbox_messages (available_at) WHERE published_at IS NULL;
CREATE TRIGGER outbox_tenant_immutable BEFORE UPDATE ON core.outbox_messages
  FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();

ALTER TABLE core.outbox_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.outbox_messages FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.outbox_messages FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
-- the relay works across tenants but only through column-limited privileges (see 0005)
CREATE POLICY relay_read ON core.outbox_messages FOR SELECT TO app_relay USING (true);
CREATE POLICY relay_mark ON core.outbox_messages FOR UPDATE TO app_relay USING (true) WITH CHECK (true);
CREATE POLICY platform_admin_all ON core.outbox_messages FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
-- Inbox: consumer-side deduplication.
CREATE TABLE core.inbox_messages (
  tenant_id    uuid NOT NULL REFERENCES core.tenants(id),
  consumer     text NOT NULL CHECK (length(consumer) BETWEEN 1 AND 120),
  event_id     uuid NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, consumer, event_id)
);
ALTER TABLE core.inbox_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.inbox_messages FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.inbox_messages FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.inbox_messages FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
-- Idempotency keys: same key + different request hash is a client error, enforced by the service layer.
CREATE TABLE core.idempotency_keys (
  tenant_id     uuid NOT NULL REFERENCES core.tenants(id),
  scope         text NOT NULL CHECK (length(scope) BETWEEN 1 AND 120),
  key           text NOT NULL CHECK (length(key) BETWEEN 8 AND 200),
  request_hash  text NOT NULL,
  status        text NOT NULL DEFAULT 'IN_PROGRESS' CHECK (status IN ('IN_PROGRESS','COMPLETED')),
  response_code int,
  response_body jsonb,
  created_at    timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL DEFAULT now() + interval '48 hours',
  PRIMARY KEY (tenant_id, scope, key)
);
CREATE INDEX idempotency_expiry_idx ON core.idempotency_keys (expires_at);
ALTER TABLE core.idempotency_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.idempotency_keys FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.idempotency_keys FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.idempotency_keys FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
-- Audit log: append-only. Privileges deny UPDATE/DELETE to the runtime; triggers deny them to everyone,
-- including the owner and superusers (unless someone deliberately disables the trigger, which is itself auditable DDL).
CREATE TABLE core.audit_log (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  branch_id      uuid,
  actor_type     text NOT NULL CHECK (actor_type IN ('USER','DEVICE','SYSTEM','PLATFORM_ADMIN')),
  actor_id       uuid,
  action         text NOT NULL CHECK (action ~ '^[a-z0-9_.]{3,120}$'),
  resource_type  text NOT NULL,
  resource_id    uuid,
  details        jsonb NOT NULL DEFAULT '{}'::jsonb,
  correlation_id uuid,
  occurred_at    timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id)
);
CREATE INDEX audit_log_tenant_time_idx ON core.audit_log (tenant_id, occurred_at DESC);
CREATE TRIGGER audit_log_no_update_delete BEFORE UPDATE OR DELETE ON core.audit_log
  FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER audit_log_no_truncate BEFORE TRUNCATE ON core.audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION core.forbid_mutation();

ALTER TABLE core.audit_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.audit_log FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.audit_log FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id())
  WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_all ON core.audit_log FOR ALL TO platform_admin
  USING (true) WITH CHECK (true);

-- ---------------------------------------------------------------------------------------------------------------
-- Event registry: global (no tenant data, so no tenant_id and no RLS). Owner domain must be a real domain code.
CREATE TABLE core.domain_event_registry (
  event_type    text NOT NULL CHECK (event_type ~ '^[a-z_]+\.[a-z_]+\.[a-z_]+$'),
  version       int  NOT NULL CHECK (version >= 1),
  owner_domain  text NOT NULL CHECK (owner_domain ~ '^D(0[1-9]|1[0-9]|2[0-4])$'),
  schema_status text NOT NULL DEFAULT 'DRAFT' CHECK (schema_status IN ('DRAFT','STABLE','DEPRECATED')),
  json_schema   jsonb NOT NULL DEFAULT '{}'::jsonb,
  description   text,
  PRIMARY KEY (event_type, version)
);

-- Seed: the events named in deliverable B. Schemas are DRAFT/empty until each owning domain defines them.
INSERT INTO core.domain_event_registry (event_type, version, owner_domain, description) VALUES
  ('memberships.membership.activated', 1, 'D05', 'Membership became active'),
  ('memberships.membership.expired',   1, 'D05', 'Membership expired'),
  ('memberships.membership.frozen',    1, 'D05', 'Membership frozen'),
  ('finance.invoice.issued',           1, 'D08', 'Invoice issued'),
  ('finance.payment.captured',         1, 'D08', 'Payment captured from a verified provider event'),
  ('finance.refund.issued',            1, 'D08', 'Refund issued'),
  ('inventory.stock.moved',            1, 'D11', 'Stock movement recorded'),
  ('pos.sale.completed',               1, 'D10', 'POS sale completed'),
  ('classes.booking.confirmed',        1, 'D13', 'Booking confirmed'),
  ('classes.booking.cancelled',        1, 'D13', 'Booking cancelled'),
  ('access.access_event.recorded',     1, 'D06', 'Access decision recorded'),
  ('clinic.approved_restriction.changed', 1, 'D17', 'Approved exercise restriction changed (only clinical contract exposed)'),
  ('hr.payroll_run.posted',            1, 'D18', 'Payroll run posted'),
  ('devices.device.heartbeat_lost',    1, 'D23', 'Device heartbeat lost');

RESET ROLE;
