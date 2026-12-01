-- 0017_core_actor_assertion.sql: follow-up F-5, trusted actor identity and audit enforcement for the privileged person operations.
-- Authorised by the owner on 2026-12-01 (selection of "F-5 authorisation" at 23:11 Africa/Cairo). Scope: ONLY the identity of the actor and the
-- audit of the privileged person steps. Not in scope and still open: blocking a SUSPENDED tenant, entitlement limits, role-change and
-- plan-change auditing (the application-layer half of F-5); the tenant context itself is still a claim (core.set_tenant); 1C-5.
-- Migrations 0012 to 0016 are NOT edited: this file only adds objects and replaces core.current_actor_id() (same signature).
--
-- WHAT CHANGES. Before: core.set_actor(uuid) stored any uuid the caller named; whoever could run SQL as app_runtime could act as anyone.
-- After: the actor is the one named by a short-lived, signed ASSERTION that only the identity issuer (outside the database) can produce:
--   token   = base64url(payload JSON) "." base64url(HMAC-SHA256(secret of key kid, the payload text exactly as sent))
--   payload = {"v":1,"kid":..,"t":tenant uuid,"a":actor uuid,"j":one-time id,"iat":epoch seconds,"exp":epoch seconds}
-- The verification secret lives in core.actor_assertion_keys, which no application role can read. The only way to obtain a verified actor is
-- core.assume_actor(token) in the same transaction (tenant context first). core.current_actor_id() RE-VERIFIES the token on every call and also
-- requires that this transaction registered its one-time id, so writing the setting directly (set_config) or presenting a captured token
-- without assume_actor yields NULL. core.set_actor(uuid) is dropped.
--
-- SECURITY DEFINER: this file introduces the FIRST SECURITY DEFINER functions of the schema. It cannot be avoided: the secret must stay
-- unreadable to app_runtime while app_runtime's own session must be able to ask "who is verified". Every definer function has a fixed
-- search_path (pg_catalog, pg_temp), names every object with its schema, contains no dynamic SQL, belongs to app_migrator and is executable
-- only by the roles listed at the end (test PM-09l / AA-* pin the exact set).
SET ROLE app_migrator;

-- ---------------------------------------------------------------- HMAC-SHA256 with the built-in sha256() (RFC 2104; no extension needed)
CREATE FUNCTION core.hmac_sha256(p_key bytea, p_msg bytea) RETURNS bytea
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
  v_k bytea := p_key;
  v_ipad bytea;
  v_opad bytea;
  i int;
BEGIN
  IF octet_length(v_k) > 64 THEN
    v_k := sha256(v_k);
  END IF;
  v_k := v_k || decode(repeat('00', 64 - octet_length(v_k)), 'hex');
  v_ipad := v_k;
  v_opad := v_k;
  FOR i IN 0..63 LOOP
    v_ipad := set_byte(v_ipad, i, get_byte(v_k, i) # 54);   -- 0x36
    v_opad := set_byte(v_opad, i, get_byte(v_k, i) # 92);   -- 0x5c
  END LOOP;
  RETURN sha256(v_opad || sha256(v_ipad || p_msg));
END $$;

-- ---------------------------------------------------------------- keys (the verification secrets; readable by nobody but the owner)
CREATE TABLE core.actor_assertion_keys (
  kid         text PRIMARY KEY CHECK (kid ~ '^[A-Za-z0-9_-]{1,32}$'),
  secret      bytea NOT NULL CHECK (octet_length(secret) >= 32),
  status      text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'RETIRED')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  retired_at  timestamptz,
  CONSTRAINT actor_assertion_keys_retired_consistent CHECK ((status = 'RETIRED') = (retired_at IS NOT NULL))
);

-- ---------------------------------------------------------------- one-time ids (replay control) and the trace of every attempt
CREATE TABLE core.actor_assertion_uses (
  jti          uuid PRIMARY KEY,
  tenant_id    uuid NOT NULL REFERENCES core.tenants(id),
  actor_id     uuid NOT NULL,
  used_in_xact xid8 NOT NULL DEFAULT pg_current_xact_id(),
  used_at      timestamptz NOT NULL DEFAULT now(),
  expires_at   timestamptz NOT NULL
);

CREATE TABLE core.actor_assertion_events (
  id               uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id        uuid NOT NULL REFERENCES core.tenants(id),
  outcome          text NOT NULL CHECK (outcome IN ('ACCEPTED', 'REFUSED')),
  reason           text NOT NULL CHECK (reason ~ '^[a-z_]{2,40}$'),
  claimed_actor_id uuid,
  claimed_jti      uuid,
  claimed_kid      text,
  backend_pid      int NOT NULL DEFAULT pg_backend_pid(),
  occurred_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX actor_assertion_events_tenant_time_idx ON core.actor_assertion_events (tenant_id, occurred_at DESC);
CREATE TRIGGER actor_assertion_events_append_only BEFORE UPDATE OR DELETE ON core.actor_assertion_events
  FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER actor_assertion_events_no_truncate BEFORE TRUNCATE ON core.actor_assertion_events
  FOR EACH STATEMENT EXECUTE FUNCTION core.forbid_mutation();

ALTER TABLE core.actor_assertion_uses ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.actor_assertion_uses FORCE ROW LEVEL SECURITY;
CREATE POLICY definer_only ON core.actor_assertion_uses FOR ALL TO app_migrator USING (true) WITH CHECK (true);
-- Structural rule S02 asks every tenant table for the standard runtime policy. Here the PRIVILEGES are what deny the runtime: it has no grant at all
-- on the uses table and SELECT only on the events table (the policy never gets a chance to allow a write).
CREATE POLICY tenant_isolation ON core.actor_assertion_uses FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id());

ALTER TABLE core.actor_assertion_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.actor_assertion_events FORCE ROW LEVEL SECURITY;
CREATE POLICY definer_insert ON core.actor_assertion_events FOR INSERT TO app_migrator WITH CHECK (true);
CREATE POLICY tenant_isolation ON core.actor_assertion_events FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id());

REVOKE ALL ON core.actor_assertion_keys, core.actor_assertion_uses, core.actor_assertion_events FROM PUBLIC;
GRANT SELECT ON core.actor_assertion_events TO app_runtime;

-- ---------------------------------------------------------------- the audit namespace "security." is written only by the database itself
-- (an application role, including platform_admin, cannot forge a security.* audit row; the definer functions below run as app_migrator)
CREATE POLICY definer_insert ON core.audit_log FOR INSERT TO app_migrator WITH CHECK (true);

CREATE FUNCTION core.audit_log_protect_security() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.action LIKE 'security.%' AND current_user <> 'app_migrator' THEN
    RAISE EXCEPTION 'audit actions in the security.* namespace are written only by the database itself' USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER audit_log_protect_security BEFORE INSERT ON core.audit_log
  FOR EACH ROW EXECUTE FUNCTION core.audit_log_protect_security();

-- ---------------------------------------------------------------- verification (internal)
-- Pure check of a token against the stored keys. Every o_* field other than o_ok and o_reason is a CLAIM until o_ok is true.
CREATE FUNCTION core.verify_actor_assertion(p_token text, p_tenant uuid,
  OUT o_ok boolean, OUT o_reason text, OUT o_tenant uuid, OUT o_actor uuid, OUT o_jti uuid, OUT o_kid text, OUT o_exp bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  c_max_ttl constant int := 300;   -- seconds an assertion may live, whatever the issuer signed
  c_skew    constant int := 30;    -- seconds of clock difference between issuer and database tolerated on "issued at"
  c_uuid    constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  v_dot int;
  v_payload text;
  v_sig text;
  v_json jsonb;
  v_secret bytea;
  v_iat bigint;
  v_now bigint;
BEGIN
  o_ok := false;
  IF p_token IS NULL OR length(p_token) > 1024 OR p_token !~ '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$' THEN
    o_reason := 'malformed';
    RETURN;
  END IF;
  v_dot := position('.' IN p_token);
  v_payload := substr(p_token, 1, v_dot - 1);
  v_sig := substr(p_token, v_dot + 1);
  BEGIN
    v_json := convert_from(decode(translate(v_payload, '-_', '+/') || repeat('=', (4 - length(v_payload) % 4) % 4), 'base64'), 'UTF8')::jsonb;
  EXCEPTION WHEN OTHERS THEN
    o_reason := 'malformed';
    RETURN;
  END;
  IF jsonb_typeof(v_json) IS DISTINCT FROM 'object'
     OR jsonb_typeof(v_json -> 'v') IS DISTINCT FROM 'number' OR (v_json ->> 'v') <> '1'
     OR jsonb_typeof(v_json -> 'kid') IS DISTINCT FROM 'string' OR (v_json ->> 'kid') !~ '^[A-Za-z0-9_-]{1,32}$'
     OR jsonb_typeof(v_json -> 't') IS DISTINCT FROM 'string' OR (v_json ->> 't') !~ c_uuid
     OR jsonb_typeof(v_json -> 'a') IS DISTINCT FROM 'string' OR (v_json ->> 'a') !~ c_uuid
     OR jsonb_typeof(v_json -> 'j') IS DISTINCT FROM 'string' OR (v_json ->> 'j') !~ c_uuid
     OR jsonb_typeof(v_json -> 'iat') IS DISTINCT FROM 'number' OR (v_json ->> 'iat') !~ '^[0-9]{1,12}$'
     OR jsonb_typeof(v_json -> 'exp') IS DISTINCT FROM 'number' OR (v_json ->> 'exp') !~ '^[0-9]{1,12}$' THEN
    o_reason := 'malformed';
    RETURN;
  END IF;
  o_kid := v_json ->> 'kid';
  o_tenant := (v_json ->> 't')::uuid;
  o_actor := (v_json ->> 'a')::uuid;
  o_jti := (v_json ->> 'j')::uuid;
  v_iat := (v_json ->> 'iat')::bigint;
  o_exp := (v_json ->> 'exp')::bigint;

  SELECT k.secret INTO v_secret FROM core.actor_assertion_keys k WHERE k.kid = o_kid AND k.status = 'ACTIVE';
  IF NOT FOUND THEN
    o_reason := 'unknown_key';
    RETURN;
  END IF;
  -- both sides are hashed before the comparison so the comparison time does not depend on how many leading bytes matched
  IF sha256(core.hmac_sha256(v_secret, convert_to(v_payload, 'UTF8')))
     IS DISTINCT FROM sha256(decode(translate(v_sig, '-_', '+/') || '=', 'base64')) THEN
    o_reason := 'bad_signature';
    RETURN;
  END IF;

  IF o_tenant IS DISTINCT FROM p_tenant THEN
    o_reason := 'tenant_mismatch';
    RETURN;
  END IF;
  v_now := floor(extract(epoch FROM now()))::bigint;
  IF o_exp <= v_iat OR o_exp - v_iat > c_max_ttl THEN
    o_reason := 'ttl_invalid';
    RETURN;
  END IF;
  IF v_iat > v_now + c_skew THEN
    o_reason := 'not_yet_valid';
    RETURN;
  END IF;
  IF o_exp <= v_now THEN
    o_reason := 'expired';
    RETURN;
  END IF;
  o_ok := true;
  o_reason := 'ok';
END $$;

-- The trace of one attempt. Refusals are also written to the server log (RAISE LOG), which survives a ROLLBACK of the caller.
CREATE FUNCTION core.record_actor_assertion_event(p_tenant uuid, p_outcome text, p_reason text, p_actor uuid, p_jti uuid, p_kid text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF p_outcome = 'REFUSED' THEN
    RAISE LOG 'actor assertion REFUSED: tenant=% reason=% claimed_actor=% jti=% kid=% pid=%', p_tenant, p_reason, p_actor, p_jti, p_kid, pg_backend_pid();
  END IF;
  INSERT INTO core.actor_assertion_events (tenant_id, outcome, reason, claimed_actor_id, claimed_jti, claimed_kid)
    VALUES (p_tenant, p_outcome, p_reason, p_actor, p_jti, left(p_kid, 32));
END $$;

-- ---------------------------------------------------------------- the public entry point: assume a verified actor for THIS transaction
-- Returns 'OK' or 'REFUSED' (the reason is in core.actor_assertion_events and the server log, not in the answer). Raises only when there is no
-- tenant context (a programming error). A refusal clears any earlier assumption of this transaction.
CREATE FUNCTION core.assume_actor(p_token text) RETURNS text
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_xact xid8 := pg_current_xact_id();
  v_used xid8;
  r record;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM set_config('app.actor_assertion', '', true);
  SELECT * INTO r FROM core.verify_actor_assertion(p_token, v_tenant);
  IF NOT r.o_ok THEN
    BEGIN
      PERFORM core.record_actor_assertion_event(v_tenant, 'REFUSED', r.o_reason, r.o_actor, r.o_jti, r.o_kid);
    EXCEPTION WHEN OTHERS THEN
      RAISE LOG 'actor assertion REFUSED and its trace row could not be written: tenant=% reason=%', v_tenant, r.o_reason;
    END;
    RETURN 'REFUSED';
  END IF;

  INSERT INTO core.actor_assertion_uses (jti, tenant_id, actor_id, expires_at) VALUES (r.o_jti, v_tenant, r.o_actor, to_timestamp(r.o_exp))
    ON CONFLICT (jti) DO NOTHING;
  SELECT u.used_in_xact INTO v_used FROM core.actor_assertion_uses u WHERE u.jti = r.o_jti;
  IF v_used IS DISTINCT FROM v_xact THEN
    BEGIN
      PERFORM core.record_actor_assertion_event(v_tenant, 'REFUSED', 'replayed', r.o_actor, r.o_jti, r.o_kid);
    EXCEPTION WHEN OTHERS THEN
      RAISE LOG 'actor assertion REFUSED (replayed) and its trace row could not be written: tenant=%', v_tenant;
    END;
    RETURN 'REFUSED';
  END IF;

  PERFORM core.record_actor_assertion_event(v_tenant, 'ACCEPTED', 'ok', r.o_actor, r.o_jti, r.o_kid);   -- a failure here stops the assumption
  PERFORM set_config('app.actor_assertion', p_token, true);
  RETURN 'OK';
END $$;

-- The verified actor of this transaction, or NULL. Re-verifies on every call: the token in the setting must be valid NOW, bound to the current
-- tenant, and its one-time id must have been registered by core.assume_actor in THIS transaction.
CREATE FUNCTION core.verified_actor(OUT o_actor uuid, OUT o_jti uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_token text := nullif(current_setting('app.actor_assertion', true), '');
  v_tenant uuid := core.current_tenant_id();
  r record;
BEGIN
  IF v_token IS NULL OR v_tenant IS NULL THEN
    RETURN;
  END IF;
  SELECT * INTO r FROM core.verify_actor_assertion(v_token, v_tenant);
  IF NOT r.o_ok THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.actor_assertion_uses u
                  WHERE u.jti = r.o_jti AND u.tenant_id = v_tenant AND u.actor_id = r.o_actor AND u.used_in_xact = pg_current_xact_id()) THEN
    RETURN;
  END IF;
  o_actor := r.o_actor;
  o_jti := r.o_jti;
END $$;

-- Same name, same signature, same return type as 0013: every function and trigger of 0013 to 0016 keeps calling it and now gets the VERIFIED actor.
CREATE OR REPLACE FUNCTION core.current_actor_id() RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid;
BEGIN
  SELECT va.o_actor INTO v_actor FROM core.verified_actor() va;
  RETURN v_actor;
END $$;

-- The unauthenticated claim is gone. Setting app.actor_id by hand has no effect on anything: nothing reads it any more.
DROP FUNCTION core.set_actor(uuid);

-- ---------------------------------------------------------------- audit enforcement for the privileged person steps
-- Every insert or update of an operation row writes an audit row that names the VERIFIED actor (NULL actor => SYSTEM). It is a trigger on the
-- table, so it fires on any path that writes the row, including direct DML by the runtime role, and the runtime cannot disable triggers.
CREATE FUNCTION core.person_operation_audit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid;
  v_jti uuid;
  v_action text;
BEGIN
  SELECT va.o_actor, va.o_jti INTO v_actor, v_jti FROM core.verified_actor() va;
  v_action := 'security.' || TG_ARGV[0] || '.' ||
              CASE WHEN TG_OP = 'INSERT' THEN 'proposed' WHEN NEW.status IS DISTINCT FROM OLD.status THEN lower(NEW.status) ELSE 'updated' END;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, TG_ARGV[0], NEW.id,
            jsonb_build_object('sql_operation', TG_OP,
                               'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                               'to_status', NEW.status,
                               'assertion_jti', v_jti));
  RETURN NULL;
END $$;

CREATE TRIGGER person_merge_operations_audit AFTER INSERT OR UPDATE ON core.person_merge_operations
  FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('person_merge_operation');
CREATE TRIGGER person_unmerge_operations_audit AFTER INSERT OR UPDATE ON core.person_unmerge_operations
  FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('person_unmerge_operation');

-- ---------------------------------------------------------------- grants: two entry points for the runtime, everything else internal
REVOKE ALL ON FUNCTION core.hmac_sha256(bytea, bytea), core.verify_actor_assertion(text, uuid), core.record_actor_assertion_event(uuid, text, text, uuid, uuid, text),
  core.assume_actor(text), core.verified_actor(), core.person_operation_audit(), core.audit_log_protect_security() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.assume_actor(text) TO app_runtime;
-- current_actor_id() keeps the EXECUTE grants it received in 0013 (app_runtime only; REPLACE preserves them).

RESET ROLE;
