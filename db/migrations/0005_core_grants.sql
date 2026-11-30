-- 0005_core_grants.sql  (Phase 1B-3)
-- Least privilege. Nothing is granted to PUBLIC. DELETE is not granted on business or kernel tables
-- except idempotency_keys (expiry cleanup).
SET ROLE app_migrator;

REVOKE ALL ON ALL TABLES IN SCHEMA core FROM PUBLIC;

-- application runtime
GRANT SELECT                         ON core.tenants               TO app_runtime;
GRANT SELECT, INSERT, UPDATE         ON core.branches              TO app_runtime;
GRANT SELECT, INSERT, UPDATE         ON core.sequence_counters     TO app_runtime;
GRANT SELECT, INSERT                 ON core.outbox_messages       TO app_runtime;
GRANT SELECT, INSERT                 ON core.inbox_messages        TO app_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON core.idempotency_keys      TO app_runtime;
GRANT SELECT, INSERT                 ON core.audit_log             TO app_runtime;
GRANT SELECT                         ON core.domain_event_registry TO app_runtime, app_relay;

-- outbox relay: reads every tenant's outbox, may change only delivery bookkeeping columns
GRANT SELECT ON core.outbox_messages TO app_relay;
GRANT UPDATE (published_at, attempts, last_error, available_at) ON core.outbox_messages TO app_relay;

-- platform operator (explicit, cross-tenant, expected to be audited by the caller)
GRANT SELECT, INSERT, UPDATE ON core.tenants           TO platform_admin;
GRANT SELECT, INSERT, UPDATE ON core.branches          TO platform_admin;
GRANT SELECT, INSERT, UPDATE ON core.sequence_counters TO platform_admin;
GRANT SELECT                 ON core.outbox_messages   TO platform_admin;
GRANT SELECT                 ON core.inbox_messages    TO platform_admin;
GRANT SELECT                 ON core.idempotency_keys  TO platform_admin;
GRANT SELECT, INSERT         ON core.audit_log         TO platform_admin;
GRANT SELECT                 ON core.domain_event_registry TO platform_admin;

RESET ROLE;
