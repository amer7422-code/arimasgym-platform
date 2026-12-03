-- 0023_core_trainer_core.sql: Phase 1C dose 1C-8 (D14 Trainer profile core, CAP-D14-01), owner authorisation of 2026-12-03 03:10 (plan
-- docs/phase-1c/PHASE-1C-8-PRE-EXECUTION-PLAN.md; the owner adopted the recommendations C8-1 to C8-9).
-- Built here (forward only; 0001 to 0022 are untouched):
--   core.trainer_profiles        the trainer profile of ONE employee (C8-1 A: employee only, no person_id); optional photo link (C8-6); stored member_visible flag (C8-9)
--   core.specialties             tenant catalogue of specialties, bilingual, no platform seed (C8-3)
--   core.trainer_specialties     link profile <-> specialty (soft: ACTIVE / REMOVED)
--   core.trainer_certifications  certification of a profile, optional evidence file, three-state verification with the verified actor (C8-4)
--   trigger on core.employees    an employee cannot be TERMINATED while a profile that is not ARCHIVED exists (C8-2: refuse, no cascade)
-- Decisions applied: C8-5 no new permission code (the application authorises; the database requires a verified actor, as 1C-5 and 1C-7);
--   C8-7 no resource row for a trainer; C8-8 the branches of a trainer are derived from the employee, no table here.
-- Notes and deviations from the plan (stated, not hidden):
--   * core.person_operation_audit() is NOT replaced. It writes the security.* row (security.trainer_profile.created, .inactive, .archived, ...). It
--     carries no old and new values for these labels, so an ordinary audit row with the detail is written by core.trainer_audit_detail(), without
--     certificate numbers, biographies or names (the plan said old and new values: they are in the ordinary row, minus personal text).
--   * The certification state column is called status (the audit function reads NEW.status): UNVERIFIED, VERIFIED, REVOKED.
--   * The specialty link is unique per pair among ACTIVE rows only (a removed link can be added again), not unique over all rows.
--   * An archived specialty and an archived profile are final (archive and create another), as for resources.
--   * No new SECURITY DEFINER function (the S05 pin stays at six); no new extension; no permission code; no platform_admin policy.
-- Limits (not hidden):
--   * Any verified actor of the tenant can write these tables (no permission code exists, C8-5); verification records a claim by an actor, nothing more.
--   * A file that becomes DELETED later leaves the link in place: the database sees metadata only, never the object store.
--   * A contractor is an employee record until a contractor domain exists (C8-1).
--   * Trainer operations are not to be enabled in a real environment before the actor issuer exists (F-5 application half is open).
SET ROLE app_migrator;

-- ---------------------------------------------------------------- trainer_profiles
CREATE TABLE core.trainer_profiles (
  id              uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  employee_id     uuid NOT NULL,
  display_name_ar text,
  display_name_en text,
  bio_ar          text,
  bio_en          text,
  photo_file_id   uuid,
  member_visible  boolean NOT NULL DEFAULT false,
  status          text NOT NULL DEFAULT 'ACTIVE',
  archived_at     timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, employee_id) REFERENCES core.employees (tenant_id, id),
  FOREIGN KEY (tenant_id, photo_file_id) REFERENCES core.file_objects (tenant_id, id),
  CONSTRAINT trainer_profiles_name_check CHECK ((display_name_ar IS NOT NULL AND length(btrim(display_name_ar)) > 0) OR (display_name_en IS NOT NULL AND length(btrim(display_name_en)) > 0)),
  CONSTRAINT trainer_profiles_name_length_check CHECK (length(display_name_ar) <= 120 AND length(display_name_en) <= 120),
  CONSTRAINT trainer_profiles_bio_length_check CHECK (length(bio_ar) <= 2000 AND length(bio_en) <= 2000),
  CONSTRAINT trainer_profiles_status_check CHECK (status IN ('ACTIVE','INACTIVE','ARCHIVED')),
  CONSTRAINT trainer_profiles_archived_check CHECK ((status = 'ARCHIVED') = (archived_at IS NOT NULL))
);
-- one profile that is not ARCHIVED per employee; an archived profile stays as history
CREATE UNIQUE INDEX trainer_profiles_one_live_per_employee_uq ON core.trainer_profiles (tenant_id, employee_id) WHERE status <> 'ARCHIVED';
CREATE INDEX trainer_profiles_employee_idx ON core.trainer_profiles (tenant_id, employee_id);
CREATE INDEX trainer_profiles_photo_idx ON core.trainer_profiles (tenant_id, photo_file_id) WHERE photo_file_id IS NOT NULL;

-- ---------------------------------------------------------------- specialties
CREATE TABLE core.specialties (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  code        text NOT NULL,
  name_ar     text,
  name_en     text,
  status      text NOT NULL DEFAULT 'ACTIVE',
  archived_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, code),
  CONSTRAINT specialties_code_check CHECK (code ~ '^[A-Z0-9_-]{1,32}$'),
  CONSTRAINT specialties_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT specialties_name_length_check CHECK (length(name_ar) <= 120 AND length(name_en) <= 120),
  CONSTRAINT specialties_status_check CHECK (status IN ('ACTIVE','ARCHIVED')),
  CONSTRAINT specialties_archived_check CHECK ((status = 'ARCHIVED') = (archived_at IS NOT NULL))
);

-- ---------------------------------------------------------------- trainer_specialties
CREATE TABLE core.trainer_specialties (
  id           uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id    uuid NOT NULL REFERENCES core.tenants(id),
  profile_id   uuid NOT NULL,
  specialty_id uuid NOT NULL,
  status       text NOT NULL DEFAULT 'ACTIVE',
  removed_at   timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, profile_id) REFERENCES core.trainer_profiles (tenant_id, id),
  FOREIGN KEY (tenant_id, specialty_id) REFERENCES core.specialties (tenant_id, id),
  CONSTRAINT trainer_specialties_status_check CHECK (status IN ('ACTIVE','REMOVED')),
  CONSTRAINT trainer_specialties_removed_check CHECK ((status = 'REMOVED') = (removed_at IS NOT NULL))
);
CREATE UNIQUE INDEX trainer_specialties_one_active_uq ON core.trainer_specialties (tenant_id, profile_id, specialty_id) WHERE status = 'ACTIVE';
CREATE INDEX trainer_specialties_specialty_idx ON core.trainer_specialties (tenant_id, specialty_id);

-- ---------------------------------------------------------------- trainer_certifications
CREATE TABLE core.trainer_certifications (
  id                uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id         uuid NOT NULL REFERENCES core.tenants(id),
  profile_id        uuid NOT NULL,
  title             text NOT NULL,
  issuer            text NOT NULL,
  certificate_no    text,
  issued_on         date NOT NULL,
  expires_on        date,
  evidence_file_id  uuid,
  status            text NOT NULL DEFAULT 'UNVERIFIED',
  verified_at       timestamptz,
  verified_by_actor uuid,
  revoked_at        timestamptz,
  revoked_reason    text,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, profile_id) REFERENCES core.trainer_profiles (tenant_id, id),
  FOREIGN KEY (tenant_id, evidence_file_id) REFERENCES core.file_objects (tenant_id, id),
  FOREIGN KEY (tenant_id, verified_by_actor) REFERENCES core.users (tenant_id, id),
  CONSTRAINT trainer_certifications_title_check CHECK (length(btrim(title)) BETWEEN 1 AND 200),
  CONSTRAINT trainer_certifications_issuer_check CHECK (length(btrim(issuer)) BETWEEN 1 AND 200),
  CONSTRAINT trainer_certifications_number_check CHECK (certificate_no IS NULL OR length(btrim(certificate_no)) BETWEEN 1 AND 64),
  CONSTRAINT trainer_certifications_issued_check CHECK (issued_on BETWEEN DATE '1950-01-01' AND DATE '2100-01-01'),
  CONSTRAINT trainer_certifications_expiry_check CHECK (expires_on IS NULL OR (expires_on >= issued_on AND expires_on <= DATE '2200-01-01')),
  CONSTRAINT trainer_certifications_status_check CHECK (status IN ('UNVERIFIED','VERIFIED','REVOKED')),
  CONSTRAINT trainer_certifications_verified_pair_check CHECK ((verified_at IS NULL) = (verified_by_actor IS NULL)),
  CONSTRAINT trainer_certifications_verified_check CHECK ((status <> 'VERIFIED' OR verified_at IS NOT NULL) AND (status <> 'UNVERIFIED' OR verified_at IS NULL)),
  CONSTRAINT trainer_certifications_revoked_check CHECK ((status = 'REVOKED') = (revoked_at IS NOT NULL) AND (status = 'REVOKED') = (revoked_reason IS NOT NULL)),
  CONSTRAINT trainer_certifications_reason_check CHECK (revoked_reason IS NULL OR length(btrim(revoked_reason)) BETWEEN 3 AND 500)
);
CREATE INDEX trainer_certifications_profile_idx ON core.trainer_certifications (tenant_id, profile_id);
CREATE INDEX trainer_certifications_evidence_idx ON core.trainer_certifications (tenant_id, evidence_file_id) WHERE evidence_file_id IS NOT NULL;
CREATE INDEX trainer_certifications_actor_idx ON core.trainer_certifications (tenant_id, verified_by_actor) WHERE verified_by_actor IS NOT NULL;

-- ---------------------------------------------------------------- helpers (SECURITY INVOKER; row security applies)
-- Lock order of the whole dose (fixed, never reversed): employee, profile, specialty or certification, file object. Locks are FOR SHARE and the status is
-- read AFTER the lock is granted, so a concurrent status change either finishes first (and is seen) or waits for this transaction.
CREATE FUNCTION core.trainer_lock_employee(p_tenant uuid, p_employee uuid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  v_status text;
BEGIN
  SELECT e.status INTO v_status FROM core.employees e WHERE e.tenant_id = p_tenant AND e.id = p_employee FOR SHARE;
  IF NOT FOUND OR v_status = 'TERMINATED' THEN
    RAISE EXCEPTION 'a trainer profile needs an employee of this tenant who is not TERMINATED' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
END $$;

CREATE FUNCTION core.trainer_check_file(p_tenant uuid, p_file uuid, p_kind text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  f core.file_objects%ROWTYPE;
BEGIN
  SELECT * INTO f FROM core.file_objects o WHERE o.tenant_id = p_tenant AND o.id = p_file FOR SHARE;
  IF NOT FOUND OR f.kind <> p_kind OR f.status <> 'AVAILABLE' THEN
    RAISE EXCEPTION 'the file must be an AVAILABLE % file of this tenant', p_kind USING ERRCODE = 'integrity_constraint_violation';
  END IF;
END $$;

-- ---------------------------------------------------------------- guards
CREATE FUNCTION core.trainer_profiles_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this trainer profile' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.resource_require_actor('create or change a trainer profile');
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' OR NEW.archived_at IS NOT NULL THEN
      RAISE EXCEPTION 'a trainer profile is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    PERFORM core.trainer_lock_employee(NEW.tenant_id, NEW.employee_id);
    IF NEW.photo_file_id IS NOT NULL THEN
      PERFORM core.trainer_check_file(NEW.tenant_id, NEW.photo_file_id, 'PHOTO');
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.employee_id <> OLD.employee_id THEN
    RAISE EXCEPTION 'the employee of a trainer profile cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ARCHIVED' THEN
    RAISE EXCEPTION 'an archived trainer profile is final; create another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'ARCHIVED' THEN
    NEW.archived_at := coalesce(NEW.archived_at, now());
  ELSIF OLD.status = 'INACTIVE' AND NEW.status = 'ACTIVE' THEN
    PERFORM core.trainer_lock_employee(NEW.tenant_id, NEW.employee_id);
  END IF;
  IF NEW.photo_file_id IS NOT NULL AND NEW.photo_file_id IS DISTINCT FROM OLD.photo_file_id THEN
    PERFORM core.trainer_check_file(NEW.tenant_id, NEW.photo_file_id, 'PHOTO');
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.specialties_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this specialty' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.resource_require_actor('create or change a specialty');
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' OR NEW.archived_at IS NOT NULL THEN
      RAISE EXCEPTION 'a specialty is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.code <> OLD.code THEN
    RAISE EXCEPTION 'the code of a specialty cannot change; archive it and create another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ARCHIVED' THEN
    RAISE EXCEPTION 'an archived specialty is final; create another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'ARCHIVED' THEN
    NEW.archived_at := coalesce(NEW.archived_at, now());
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.trainer_specialties_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_profile text;
  v_specialty text;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this specialty link' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.resource_require_actor('link or unlink a specialty');
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' OR NEW.removed_at IS NOT NULL THEN
      RAISE EXCEPTION 'a specialty link is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT p.status INTO v_profile FROM core.trainer_profiles p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.profile_id FOR SHARE;
    IF NOT FOUND OR v_profile = 'ARCHIVED' THEN
      RAISE EXCEPTION 'a specialty needs a trainer profile of this tenant that is not ARCHIVED' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT s.status INTO v_specialty FROM core.specialties s WHERE s.tenant_id = NEW.tenant_id AND s.id = NEW.specialty_id FOR SHARE;
    IF NOT FOUND OR v_specialty <> 'ACTIVE' THEN
      RAISE EXCEPTION 'the specialty must be an ACTIVE specialty of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.profile_id <> OLD.profile_id OR NEW.specialty_id <> OLD.specialty_id THEN
    RAISE EXCEPTION 'the profile and the specialty of a link cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'REMOVED' THEN
    RAISE EXCEPTION 'a removed specialty link is final; add the specialty again' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'REMOVED' THEN
    NEW.removed_at := coalesce(NEW.removed_at, now());
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.trainer_certifications_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_profile text;
  v_actor uuid;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this certification' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.resource_require_actor('create or change a certification');
  SELECT p.status INTO v_profile FROM core.trainer_profiles p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.profile_id FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'a certification needs a trainer profile of this tenant' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF v_profile = 'ARCHIVED' THEN
      RAISE EXCEPTION 'a certification cannot be added to an ARCHIVED trainer profile' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.status <> 'UNVERIFIED' OR NEW.verified_at IS NOT NULL OR NEW.verified_by_actor IS NOT NULL OR NEW.revoked_at IS NOT NULL OR NEW.revoked_reason IS NOT NULL THEN
      RAISE EXCEPTION 'a certification is created UNVERIFIED with no verification or revocation fields' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.evidence_file_id IS NOT NULL THEN
      PERFORM core.trainer_check_file(NEW.tenant_id, NEW.evidence_file_id, 'DOCUMENT');
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.profile_id <> OLD.profile_id OR NEW.title <> OLD.title OR NEW.issuer <> OLD.issuer OR NEW.certificate_no IS DISTINCT FROM OLD.certificate_no
     OR NEW.issued_on <> OLD.issued_on THEN
    RAISE EXCEPTION 'profile, title, issuer, number and issue date of a certification cannot change; revoke it and add another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'REVOKED' THEN
    RAISE EXCEPTION 'a revoked certification is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'REVOKED' THEN
    -- revocation is allowed at any time, with a reason; nothing else may change in the same statement
    IF NEW.expires_on IS DISTINCT FROM OLD.expires_on OR NEW.evidence_file_id IS DISTINCT FROM OLD.evidence_file_id THEN
      RAISE EXCEPTION 'revoke a certification without changing anything else' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.revoked_at := coalesce(NEW.revoked_at, now());
    RETURN NEW;
  END IF;
  IF v_profile = 'ARCHIVED' THEN
    RAISE EXCEPTION 'a certification of an ARCHIVED trainer profile cannot be changed (it can be revoked)' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'VERIFIED' AND NEW.status = 'UNVERIFIED' THEN
    RAISE EXCEPTION 'a verified certification cannot go back to UNVERIFIED' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'VERIFIED' AND NEW.status = 'VERIFIED' AND (NEW.verified_at IS DISTINCT FROM OLD.verified_at OR NEW.verified_by_actor IS DISTINCT FROM OLD.verified_by_actor) THEN
    RAISE EXCEPTION 'a certification is already verified' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'UNVERIFIED' AND NEW.status = 'VERIFIED' THEN
    -- the verifier is the verified actor of this transaction, never a value supplied by the caller
    v_actor := core.current_actor_id();
    IF v_actor IS NULL THEN
      RAISE EXCEPTION 'a verified actor is required to verify a certification' USING ERRCODE = 'insufficient_privilege';
    END IF;
    NEW.verified_at := now();
    NEW.verified_by_actor := v_actor;
  ELSIF NEW.verified_at IS DISTINCT FROM OLD.verified_at OR NEW.verified_by_actor IS DISTINCT FROM OLD.verified_by_actor THEN
    RAISE EXCEPTION 'the verification fields change only through verification' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.evidence_file_id IS NOT NULL AND NEW.evidence_file_id IS DISTINCT FROM OLD.evidence_file_id THEN
    PERFORM core.trainer_check_file(NEW.tenant_id, NEW.evidence_file_id, 'DOCUMENT');
  END IF;
  RETURN NEW;
END $$;

-- C8-2: an employee cannot be TERMINATED while a trainer profile that is not ARCHIVED exists. A separate trigger: the 0018 guards are not edited.
-- It fires after the UPDATE has locked the employee row; a profile insert or activation share-locks that row first, so one of the two sees the other.
CREATE FUNCTION core.employees_trainer_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  IF EXISTS (SELECT 1 FROM core.trainer_profiles p WHERE p.tenant_id = NEW.tenant_id AND p.employee_id = NEW.id AND p.status <> 'ARCHIVED') THEN
    RAISE EXCEPTION 'an employee with a trainer profile that is not ARCHIVED cannot be terminated; archive the profile first' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- ordinary audit row with the detail the security row does not carry (no personal text)
CREATE FUNCTION core.trainer_audit_detail() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_actor uuid := core.current_actor_id();
  v_label text;
  v_action text;
  v_details jsonb;
BEGIN
  v_label := CASE TG_TABLE_NAME WHEN 'trainer_profiles' THEN 'trainer_profile' WHEN 'specialties' THEN 'specialty'
                                WHEN 'trainer_specialties' THEN 'trainer_specialty' ELSE 'trainer_certification' END;
  v_action := v_label || CASE WHEN TG_OP = 'INSERT' THEN '.create' WHEN NEW.status IS DISTINCT FROM OLD.status THEN '.status_change' ELSE '.update' END;
  v_details := jsonb_build_object('from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, 'to_status', NEW.status);
  IF TG_TABLE_NAME = 'trainer_profiles' THEN
    v_details := v_details || jsonb_build_object('employee_id', NEW.employee_id, 'photo_file_id', NEW.photo_file_id, 'member_visible', NEW.member_visible);
  ELSIF TG_TABLE_NAME = 'specialties' THEN
    v_details := v_details || jsonb_build_object('code', NEW.code);
  ELSIF TG_TABLE_NAME = 'trainer_specialties' THEN
    v_details := v_details || jsonb_build_object('profile_id', NEW.profile_id, 'specialty_id', NEW.specialty_id);
  ELSE
    v_details := v_details || jsonb_build_object('profile_id', NEW.profile_id, 'evidence_file_id', NEW.evidence_file_id, 'issued_on', NEW.issued_on,
                                                 'expires_on', NEW.expires_on, 'verified_by_actor', NEW.verified_by_actor);
  END IF;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, v_label, NEW.id, v_details);
  RETURN NULL;
END $$;

-- ---------------------------------------------------------------- triggers
CREATE TRIGGER trainer_profiles_guard BEFORE INSERT OR UPDATE ON core.trainer_profiles FOR EACH ROW EXECUTE FUNCTION core.trainer_profiles_guard();
CREATE TRIGGER specialties_guard BEFORE INSERT OR UPDATE ON core.specialties FOR EACH ROW EXECUTE FUNCTION core.specialties_guard();
CREATE TRIGGER trainer_specialties_guard BEFORE INSERT OR UPDATE ON core.trainer_specialties FOR EACH ROW EXECUTE FUNCTION core.trainer_specialties_guard();
CREATE TRIGGER trainer_certifications_guard BEFORE INSERT OR UPDATE ON core.trainer_certifications FOR EACH ROW EXECUTE FUNCTION core.trainer_certifications_guard();
CREATE TRIGGER employees_trainer_guard BEFORE UPDATE ON core.employees FOR EACH ROW
  WHEN (NEW.status = 'TERMINATED' AND OLD.status <> 'TERMINATED') EXECUTE FUNCTION core.employees_trainer_guard();

DO $$
DECLARE
  t text;
  lbl text;
BEGIN
  FOREACH t IN ARRAY ARRAY['trainer_profiles','specialties','trainer_specialties','trainer_certifications'] LOOP
    lbl := CASE t WHEN 'trainer_profiles' THEN 'trainer_profile' WHEN 'specialties' THEN 'specialty' WHEN 'trainer_specialties' THEN 'trainer_specialty' ELSE 'trainer_certification' END;
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON core.%I FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at()', t || '_touch', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON core.%I FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change()', t || '_tenant_immutable', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON core.%I FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation()', t || '_no_delete', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE ON core.%I FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit(%L, %L)', t || '_audit', t, lbl, 'created');
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE ON core.%I FOR EACH ROW EXECUTE FUNCTION core.trainer_audit_detail()', t || '_audit_detail', t);
    -- RLS
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.trainer_profiles, core.specialties, core.trainer_specialties, core.trainer_certifications FROM PUBLIC;
GRANT SELECT, INSERT ON core.trainer_profiles, core.specialties, core.trainer_specialties, core.trainer_certifications TO app_runtime;
GRANT UPDATE (display_name_ar, display_name_en, bio_ar, bio_en, photo_file_id, member_visible, status, archived_at) ON core.trainer_profiles TO app_runtime;
GRANT UPDATE (name_ar, name_en, status, archived_at) ON core.specialties TO app_runtime;
GRANT UPDATE (status, removed_at) ON core.trainer_specialties TO app_runtime;
GRANT UPDATE (expires_on, evidence_file_id, status, verified_at, verified_by_actor, revoked_at, revoked_reason) ON core.trainer_certifications TO app_runtime;
REVOKE ALL ON FUNCTION core.trainer_lock_employee(uuid, uuid), core.trainer_check_file(uuid, uuid, text), core.trainer_profiles_guard(), core.specialties_guard(),
  core.trainer_specialties_guard(), core.trainer_certifications_guard(), core.employees_trainer_guard(), core.trainer_audit_detail() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.trainer_lock_employee(uuid, uuid), core.trainer_check_file(uuid, uuid, text) TO app_runtime;

RESET ROLE;
