-- 0011_core_person.sql: Phase 1C dose 1C-4: Person model (M-10) and consent records.
-- Owner decisions of 2026-12-01 (M-10, adopted): ONE Person row per tenant; no identity is shared across tenants (a human in two tenants
--   is two rows); NO automatic merge; duplicate detection by the normalised phone number, unique per tenant; merge is a manual, audited
--   action by an authorised staff user; consent is recorded per person and purpose.
-- Built here: persons, person_merges (append-only), consent_records (append-only), four functions, guards.
-- NOT built here (each is an open point in the gate file): reversal of a merge (the merged row is kept, so a later audited action can do it);
--   repointing of role-specific records (members, leads, employees do not exist yet: D04/D05/D14/D18); a link users.person_id; erasure;
--   a catalogue of consent purposes (only a code format is enforced); a permission code for merging (the 11-code catalogue is the V1
--   baseline, so merge_persons checks that the actor is an ACTIVE staff user of the tenant and nothing more; the application must check
--   its permission first).
-- Platform operator: no access at all (no grant, no policy): personal data of a tenant's people is not the platform's to read.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- persons
CREATE TABLE core.persons (
  id           uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id    uuid NOT NULL REFERENCES core.tenants(id),
  display_name text NOT NULL,
  phone_e164   text,
  email        text,
  status       text NOT NULL DEFAULT 'ACTIVE',
  merged_into  uuid,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, merged_into) REFERENCES core.persons (tenant_id, id),
  CONSTRAINT persons_name_check CHECK (btrim(display_name) <> '' AND length(display_name) <= 200),
  CONSTRAINT persons_phone_check CHECK (phone_e164 IS NULL OR phone_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  CONSTRAINT persons_email_check CHECK (email IS NULL OR (email = lower(email) AND email ~ '^[^@[:space:]]+@[^@[:space:]]+$')),
  CONSTRAINT persons_status_check CHECK (status IN ('ACTIVE','MERGED')),
  CONSTRAINT persons_merged_into_check CHECK ((status = 'MERGED') = (merged_into IS NOT NULL) AND merged_into IS DISTINCT FROM id)
);
-- one ACTIVE person per normalised phone in a tenant; a MERGED row keeps its phone for history and does not take part
CREATE UNIQUE INDEX persons_tenant_phone_active_uq ON core.persons (tenant_id, phone_e164) WHERE status = 'ACTIVE' AND phone_e164 IS NOT NULL;

-- ---------------------------------------------------------------- person_merges (append-only: who merged whom, when, why)
CREATE TABLE core.person_merges (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  survivor_id uuid NOT NULL,
  merged_id   uuid NOT NULL,
  merged_by   uuid NOT NULL,
  reason      text NOT NULL,
  merged_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, merged_id),
  FOREIGN KEY (tenant_id, survivor_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, merged_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, merged_by) REFERENCES core.users (tenant_id, id),
  CONSTRAINT person_merges_distinct_check CHECK (survivor_id <> merged_id),
  CONSTRAINT person_merges_reason_check CHECK (length(btrim(reason)) BETWEEN 3 AND 1000)
);

-- ---------------------------------------------------------------- consent_records (append-only: one row per decision)
CREATE TABLE core.consent_records (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  person_id   uuid NOT NULL,
  purpose     text NOT NULL,
  decision    text NOT NULL,
  decided_at  timestamptz NOT NULL DEFAULT now(),
  recorded_by uuid NOT NULL,
  evidence    text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (tenant_id, person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, recorded_by) REFERENCES core.users (tenant_id, id),
  CONSTRAINT consent_records_purpose_check CHECK (purpose ~ '^[a-z][a-z0-9_.]{2,60}$'),
  CONSTRAINT consent_records_decision_check CHECK (decision IN ('GRANTED','WITHDRAWN')),
  CONSTRAINT consent_records_evidence_check CHECK (evidence IS NULL OR length(evidence) BETWEEN 1 AND 500)
);
CREATE INDEX consent_records_latest_idx ON core.consent_records (tenant_id, person_id, purpose, decided_at DESC, id DESC);

-- ---------------------------------------------------------------- phone helpers
-- Normalisation without a default country (none is decided): strips spaces, dots, dashes and brackets, turns a leading 00 into +,
-- and returns NULL unless the result is E.164. The application must send the country code.
CREATE FUNCTION core.normalize_phone_e164(p_phone text) RETURNS text
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE v text;
BEGIN
  IF p_phone IS NULL THEN RETURN NULL; END IF;
  v := regexp_replace(p_phone, '[[:space:]().-]', '', 'g');
  IF v ~ '^00' THEN v := '+' || substr(v, 3); END IF;
  IF v ~ '^\+[1-9][0-9]{7,14}$' THEN RETURN v; END IF;
  RETURN NULL;
END $$;

-- The ACTIVE person of the caller's tenant holding this phone, or NULL. RLS applies (not SECURITY DEFINER).
CREATE FUNCTION core.find_person_by_phone(p_phone text) RETURNS uuid
LANGUAGE plpgsql STABLE AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_phone text := core.normalize_phone_e164(p_phone);
  v_id uuid;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_phone IS NULL THEN RETURN NULL; END IF;
  SELECT id INTO v_id FROM core.persons WHERE tenant_id = v_tenant AND status = 'ACTIVE' AND phone_e164 = v_phone;
  RETURN v_id;
END $$;

-- ---------------------------------------------------------------- guards
CREATE FUNCTION core.persons_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a person is created ACTIVE; MERGED is reached only through a merge' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'MERGED' THEN
    IF NEW.display_name IS DISTINCT FROM OLD.display_name OR NEW.phone_e164 IS DISTINCT FROM OLD.phone_e164
       OR NEW.email IS DISTINCT FROM OLD.email OR NEW.status IS DISTINCT FROM OLD.status OR NEW.merged_into IS DISTINCT FROM OLD.merged_into THEN
      RAISE EXCEPTION 'a merged person cannot change; reversing a merge is a separate audited action that does not exist yet' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.status = 'MERGED' THEN
    IF NOT EXISTS (SELECT 1 FROM core.person_merges m
                    WHERE m.tenant_id = NEW.tenant_id AND m.merged_id = NEW.id AND m.survivor_id = NEW.merged_into) THEN
      RAISE EXCEPTION 'a person becomes MERGED only together with a person_merges record naming the survivor' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- A merge needs two different ACTIVE persons of the tenant and an ACTIVE staff user as the actor. Both persons are locked in id order,
-- so two merges that cross each other cannot both pass.
CREATE FUNCTION core.person_merges_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this merge' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM 1 FROM core.persons WHERE tenant_id = NEW.tenant_id AND id IN (NEW.survivor_id, NEW.merged_id) ORDER BY id FOR UPDATE;
  SELECT count(*) = 2 INTO v_ok FROM core.persons
   WHERE tenant_id = NEW.tenant_id AND id IN (NEW.survivor_id, NEW.merged_id) AND status = 'ACTIVE';
  IF NOT v_ok THEN
    RAISE EXCEPTION 'both persons must exist in this tenant and be ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.users u WHERE u.tenant_id = NEW.tenant_id AND u.id = NEW.merged_by
                  AND u.principal_type = 'STAFF' AND u.status = 'ACTIVE' AND u.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'only an ACTIVE staff user can merge persons' USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN NEW;
END $$;

-- Deferred to commit: a merge record without the matching MERGED person (or the reverse) cannot be committed.
CREATE FUNCTION core.person_merges_consistency() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  IF NOT EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.merged_id
                  AND p.status = 'MERGED' AND p.merged_into = NEW.survivor_id) THEN
    RAISE EXCEPTION 'a merge record needs its merged person to be MERGED into the survivor' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NULL;
END $$;

-- A consent decision is recorded for an ACTIVE person by an ACTIVE user of the tenant (staff, or the member user giving it).
CREATE FUNCTION core.consent_records_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE v_tenant uuid := core.current_tenant_id();
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this consent record' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.person_id AND p.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'consent is recorded for an ACTIVE person only' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.users u WHERE u.tenant_id = NEW.tenant_id AND u.id = NEW.recorded_by
                  AND u.status = 'ACTIVE' AND u.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'consent is recorded by an ACTIVE user' USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER persons_guard BEFORE INSERT OR UPDATE ON core.persons FOR EACH ROW EXECUTE FUNCTION core.persons_guard();
CREATE TRIGGER persons_touch BEFORE UPDATE ON core.persons FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER persons_tenant_immutable BEFORE UPDATE ON core.persons FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER person_merges_guard BEFORE INSERT ON core.person_merges FOR EACH ROW EXECUTE FUNCTION core.person_merges_guard();
CREATE CONSTRAINT TRIGGER person_merges_consistency AFTER INSERT ON core.person_merges DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION core.person_merges_consistency();
CREATE TRIGGER person_merges_immutable BEFORE UPDATE OR DELETE ON core.person_merges FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER consent_records_guard BEFORE INSERT ON core.consent_records FOR EACH ROW EXECUTE FUNCTION core.consent_records_guard();
CREATE TRIGGER consent_records_immutable BEFORE UPDATE OR DELETE ON core.consent_records FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();

-- ---------------------------------------------------------------- merge and consent query
-- The manual, audited merge. Inserts the merge record, marks the person MERGED and writes the audit row in the caller's transaction.
-- Authorisation to CALL it is the application's duty (no permission code exists for it yet); the database checks the actor is an
-- ACTIVE staff user and cannot authenticate who the caller really is (follow-up F-5). Returns the merge id.
CREATE FUNCTION core.merge_persons(p_survivor uuid, p_merged uuid, p_actor uuid, p_reason text) RETURNS uuid
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_id uuid;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason)
    VALUES (v_tenant, p_survivor, p_merged, p_actor, p_reason) RETURNING id INTO v_id;
  UPDATE core.persons SET status = 'MERGED', merged_into = p_survivor WHERE tenant_id = v_tenant AND id = p_merged;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', p_actor, 'person.merged', 'person', p_survivor,
            jsonb_build_object('merge_id', v_id, 'merged_id', p_merged, 'reason', p_reason));
  RETURN v_id;
END $$;

-- Does this ACTIVE person currently consent to this purpose? The latest decision wins; no decision, a withdrawal, an unknown person or a
-- MERGED person all answer false (deny by default). Consent given by a merged person is NOT inherited by the survivor.
CREATE FUNCTION core.has_consent(p_person uuid, p_purpose text) RETURNS boolean
LANGUAGE plpgsql STABLE AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_decision text;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_person IS NULL OR p_purpose IS NULL THEN RETURN false; END IF;
  SELECT c.decision INTO v_decision
    FROM core.consent_records c JOIN core.persons p ON p.tenant_id = c.tenant_id AND p.id = c.person_id
   WHERE c.tenant_id = v_tenant AND c.person_id = p_person AND c.purpose = p_purpose AND p.status = 'ACTIVE'
   ORDER BY c.decided_at DESC, c.id DESC LIMIT 1;
  RETURN coalesce(v_decision = 'GRANTED', false);
END $$;

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['persons','person_merges','consent_records'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.persons, core.person_merges, core.consent_records FROM PUBLIC;
GRANT SELECT, INSERT ON core.persons, core.person_merges, core.consent_records TO app_runtime;
GRANT UPDATE (display_name, phone_e164, email, status, merged_into) ON core.persons TO app_runtime;
REVOKE ALL ON FUNCTION core.normalize_phone_e164(text), core.find_person_by_phone(text), core.merge_persons(uuid, uuid, uuid, text),
  core.has_consent(uuid, text), core.persons_guard(), core.person_merges_guard(), core.person_merges_consistency(), core.consent_records_guard() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.normalize_phone_e164(text), core.find_person_by_phone(text), core.merge_persons(uuid, uuid, uuid, text),
  core.has_consent(uuid, text) TO app_runtime;

RESET ROLE;
