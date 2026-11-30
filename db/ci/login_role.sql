-- CI / test only. A LOGIN role that is a plain member of app_runtime, so the Prisma tests connect the way the
-- application will (a non-superuser without BYPASSRLS), not as the postgres superuser.
-- This password is a throwaway test value. Real credentials are never committed.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'gym_app') THEN
    CREATE ROLE gym_app LOGIN PASSWORD 'gym_app_pw'
      NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS INHERIT IN ROLE app_runtime;
  END IF;
END $$;
