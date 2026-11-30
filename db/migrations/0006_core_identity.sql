-- 0006_core_identity.sql: Phase 1C dose 1C-1 (D01): users, credentials, mobile devices, sessions, rotating refresh tokens, MFA.
-- Decisions (owner, 2026-12-01): M-07/U-08 first tenant = Sudan; members log in by phone OTP (E.164 is the member identifier,
-- email optional); staff use email + password + MFA. Design source: docs/phase-1a/F-security-financial-event-architecture.md F2.
-- Not in this dose: platform-admin principals, recovery codes, the OTP code store (OtpSender is application code), permissions (1C-2).
-- Every table here is tenant-owned: RLS enabled + forced, tenant_isolation for app_runtime, composite FKs on tenant_id.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- users
CREATE TABLE core.users (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  principal_type text NOT NULL,
  email          text,
  phone_e164     text,
  display_name   text,
  status         text NOT NULL DEFAULT 'INVITED',
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  deleted_at     timestamptz,
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, id, principal_type),
  CONSTRAINT users_principal_type_check CHECK (principal_type IN ('STAFF','MEMBER')),
  CONSTRAINT users_status_check CHECK (status IN ('INVITED','ACTIVE','LOCKED','DISABLED')),
  CONSTRAINT users_contact_check CHECK (
    CASE principal_type WHEN 'STAFF' THEN email IS NOT NULL WHEN 'MEMBER' THEN phone_e164 IS NOT NULL ELSE true END),
  CONSTRAINT users_email_check CHECK (email IS NULL OR (email = lower(email) AND email ~ '^[^@[:space:]]+@[^@[:space:]]+$')),
  CONSTRAINT users_phone_check CHECK (phone_e164 IS NULL OR phone_e164 ~ '^\+[1-9][0-9]{7,14}$')
);
-- email is stored lower-case (users_email_check), so a plain partial unique index is case-insensitive in effect
CREATE UNIQUE INDEX users_tenant_email_uq ON core.users (tenant_id, email) WHERE email IS NOT NULL;
CREATE UNIQUE INDEX users_tenant_phone_uq ON core.users (tenant_id, phone_e164) WHERE phone_e164 IS NOT NULL;

-- ---------------------------------------------------------------- user_credentials (staff only: the FK pins principal_type)
CREATE TABLE core.user_credentials (
  id                  uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id           uuid NOT NULL REFERENCES core.tenants(id),
  user_id             uuid NOT NULL,
  principal_type      text NOT NULL DEFAULT 'STAFF',
  password_hash       text NOT NULL,
  algorithm           text NOT NULL,
  failed_attempts     integer NOT NULL DEFAULT 0,
  locked_until        timestamptz,
  password_changed_at timestamptz NOT NULL DEFAULT now(),
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, user_id),
  FOREIGN KEY (tenant_id, user_id, principal_type) REFERENCES core.users (tenant_id, id, principal_type),
  CONSTRAINT user_credentials_principal_check CHECK (principal_type = 'STAFF'),
  CONSTRAINT user_credentials_algorithm_check CHECK (algorithm IN ('argon2id','scrypt')),
  CONSTRAINT user_credentials_failed_attempts_check CHECK (failed_attempts >= 0),
  CONSTRAINT user_credentials_hash_check CHECK (length(password_hash) >= 20)
);

-- ---------------------------------------------------------------- mobile_devices (members only)
CREATE TABLE core.mobile_devices (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  user_id        uuid NOT NULL,
  principal_type text NOT NULL DEFAULT 'MEMBER',
  platform       text NOT NULL,
  public_key     bytea NOT NULL,
  label          text,
  last_seen_at   timestamptz,
  revoked_at     timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, public_key),
  FOREIGN KEY (tenant_id, user_id, principal_type) REFERENCES core.users (tenant_id, id, principal_type),
  CONSTRAINT mobile_devices_principal_check CHECK (principal_type = 'MEMBER'),
  CONSTRAINT mobile_devices_platform_check CHECK (platform IN ('ANDROID','IOS')),
  CONSTRAINT mobile_devices_public_key_check CHECK (octet_length(public_key) = 32)
);

-- ---------------------------------------------------------------- sessions (the refresh-token family)
CREATE TABLE core.sessions (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  user_id        uuid NOT NULL,
  principal_type text NOT NULL,
  device_id      uuid,
  expires_at     timestamptz NOT NULL,
  revoked_at     timestamptz,
  revoked_reason text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, user_id, principal_type) REFERENCES core.users (tenant_id, id, principal_type),
  FOREIGN KEY (tenant_id, device_id) REFERENCES core.mobile_devices (tenant_id, id),
  CONSTRAINT sessions_device_member_check CHECK ((principal_type = 'MEMBER') = (device_id IS NOT NULL)),
  CONSTRAINT sessions_revoked_check CHECK ((revoked_at IS NULL) = (revoked_reason IS NULL)),
  CONSTRAINT sessions_revoked_reason_check CHECK (revoked_reason IS NULL OR revoked_reason IN ('LOGOUT','REUSE_DETECTED','ADMIN','PASSWORD_CHANGE','DEVICE_REVOKED')),
  CONSTRAINT sessions_principal_type_check CHECK (principal_type IN ('STAFF','MEMBER'))
);
CREATE INDEX sessions_user_idx ON core.sessions (tenant_id, user_id);

-- ---------------------------------------------------------------- refresh_tokens (only the SHA-256 hash is stored)
CREATE TABLE core.refresh_tokens (
  id         uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id  uuid NOT NULL REFERENCES core.tenants(id),
  session_id uuid NOT NULL,
  token_hash bytea NOT NULL,
  expires_at timestamptz NOT NULL,
  used_at    timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, token_hash),
  FOREIGN KEY (tenant_id, session_id) REFERENCES core.sessions (tenant_id, id),
  CONSTRAINT refresh_tokens_hash_check CHECK (octet_length(token_hash) = 32)
);
CREATE INDEX refresh_tokens_session_idx ON core.refresh_tokens (tenant_id, session_id);

-- ---------------------------------------------------------------- mfa_factors (staff only; secret is encrypted by the application)
CREATE TABLE core.mfa_factors (
  id                uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id         uuid NOT NULL REFERENCES core.tenants(id),
  user_id           uuid NOT NULL,
  principal_type    text NOT NULL DEFAULT 'STAFF',
  kind              text NOT NULL DEFAULT 'TOTP',
  secret_ciphertext bytea NOT NULL,
  confirmed_at      timestamptz,
  last_used_counter bigint,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (tenant_id, user_id, principal_type) REFERENCES core.users (tenant_id, id, principal_type),
  CONSTRAINT mfa_factors_principal_check CHECK (principal_type = 'STAFF'),
  CONSTRAINT mfa_factors_kind_check CHECK (kind = 'TOTP'),
  CONSTRAINT mfa_factors_counter_check CHECK (last_used_counter IS NULL OR last_used_counter >= 0)
);
CREATE UNIQUE INDEX mfa_one_confirmed_idx ON core.mfa_factors (tenant_id, user_id) WHERE confirmed_at IS NOT NULL;

-- ---------------------------------------------------------------- triggers
CREATE TRIGGER users_touch BEFORE UPDATE ON core.users FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER user_credentials_touch BEFORE UPDATE ON core.user_credentials FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER mobile_devices_touch BEFORE UPDATE ON core.mobile_devices FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER sessions_touch BEFORE UPDATE ON core.sessions FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER mfa_factors_touch BEFORE UPDATE ON core.mfa_factors FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER users_tenant_immutable BEFORE UPDATE ON core.users FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER user_credentials_tenant_immutable BEFORE UPDATE ON core.user_credentials FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER mobile_devices_tenant_immutable BEFORE UPDATE ON core.mobile_devices FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER sessions_tenant_immutable BEFORE UPDATE ON core.sessions FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER refresh_tokens_tenant_immutable BEFORE UPDATE ON core.refresh_tokens FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER mfa_factors_tenant_immutable BEFORE UPDATE ON core.mfa_factors FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['users','user_credentials','mobile_devices','sessions','refresh_tokens','mfa_factors'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;
-- the platform operator may read who exists and which sessions are live, never credentials, tokens or MFA secrets
CREATE POLICY platform_admin_read ON core.users FOR SELECT TO platform_admin USING (true);
CREATE POLICY platform_admin_read ON core.sessions FOR SELECT TO platform_admin USING (true);

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, no DELETE)
REVOKE ALL ON core.users, core.user_credentials, core.mobile_devices, core.sessions, core.refresh_tokens, core.mfa_factors FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE ON core.users, core.user_credentials, core.mobile_devices, core.sessions, core.mfa_factors TO app_runtime;
GRANT SELECT, INSERT ON core.refresh_tokens TO app_runtime;
GRANT UPDATE (used_at) ON core.refresh_tokens TO app_runtime;
GRANT SELECT ON core.users, core.sessions TO platform_admin;

-- ---------------------------------------------------------------- rotation
-- Rotates one refresh token inside the caller's tenant context (RLS applies; this is NOT SECURITY DEFINER).
-- Returns a status instead of raising, so that the revoke done on reuse is committed with the caller's transaction:
--   ROTATED, UNKNOWN, EXPIRED, REVOKED, REUSE_DETECTED. Two concurrent rotations of the same token: the second one waits on the
--   row lock, then sees used_at and is treated as reuse (there is no grace window; a client that double-sends loses its session).
CREATE FUNCTION core.rotate_refresh_token(p_old_hash bytea, p_new_hash bytea, p_new_expires timestamptz)
RETURNS TABLE (status text, session_id uuid, user_id uuid)
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  rt core.refresh_tokens%ROWTYPE;
  s  core.sessions%ROWTYPE;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO rt FROM core.refresh_tokens WHERE tenant_id = v_tenant AND token_hash = p_old_hash FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT 'UNKNOWN'::text, NULL::uuid, NULL::uuid; RETURN;
  END IF;
  SELECT * INTO s FROM core.sessions WHERE tenant_id = v_tenant AND id = rt.session_id FOR UPDATE;
  IF s.revoked_at IS NOT NULL THEN
    RETURN QUERY SELECT 'REVOKED'::text, s.id, s.user_id; RETURN;
  END IF;
  IF rt.used_at IS NOT NULL THEN
    UPDATE core.sessions SET revoked_at = now(), revoked_reason = 'REUSE_DETECTED' WHERE tenant_id = v_tenant AND id = s.id;
    RETURN QUERY SELECT 'REUSE_DETECTED'::text, s.id, s.user_id; RETURN;
  END IF;
  IF rt.expires_at <= now() OR s.expires_at <= now() THEN
    RETURN QUERY SELECT 'EXPIRED'::text, s.id, s.user_id; RETURN;
  END IF;
  UPDATE core.refresh_tokens SET used_at = now() WHERE tenant_id = v_tenant AND id = rt.id;
  INSERT INTO core.refresh_tokens (tenant_id, session_id, token_hash, expires_at)
    VALUES (v_tenant, s.id, p_new_hash, least(p_new_expires, s.expires_at));
  RETURN QUERY SELECT 'ROTATED'::text, s.id, s.user_id;
END $$;
REVOKE ALL ON FUNCTION core.rotate_refresh_token(bytea, bytea, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.rotate_refresh_token(bytea, bytea, timestamptz) TO app_runtime;

RESET ROLE;
