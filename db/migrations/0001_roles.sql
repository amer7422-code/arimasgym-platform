-- 0001_roles.sql  (Phase 1B-3)
-- Cluster-level roles. All are NOLOGIN here: LOGIN and passwords are granted outside migrations
-- (deployment secrets), never committed. None may bypass RLS and none is superuser.
--
--   app_migrator   owns every object; used only by the migration runner
--   app_runtime    the application: DML only, subject to RLS, not an owner
--   app_relay      outbox relay: reads all tenants' outbox, may only update delivery columns
--   app_reporting  reserved for read-model access (no grants yet)
--   platform_admin explicit cross-tenant operator path; every use must be audited
--   clinic_runtime reserved for the D17 clinical schema (Phase 1F); no grants yet

DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['app_migrator','app_runtime','app_relay','app_reporting','platform_admin','clinic_runtime'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS', r);
    END IF;
  END LOOP;
  EXECUTE format('GRANT CREATE ON DATABASE %I TO app_migrator', current_database());
END $$;
