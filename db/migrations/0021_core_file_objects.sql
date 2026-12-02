-- 0021_core_file_objects.sql: Phase 1C dose 1C-7 (FileObject metadata, tenant-scoped access), owner instruction of 2026-12-02 21:15 ("start 1C-7 only").
-- Built here (forward only; 0001 to 0020 are untouched):
--   core.file_objects            metadata of one stored file: tenant, kind, state, object key, content type, size, checksum. NO file content.
--   core.file_objects_guard      state machine and frozen fields; storage quota check
--   core.file_storage_used()     bytes of the tenant's files that are not DELETED (runtime, tenant context required)
--   F-5 audit                    every insert and change writes a security.file_object.* audit row naming the VERIFIED actor, if one was established
-- PROVISIONAL VALUES (owner, 2026-12-02 21:15: "use your recommendations temporarily"; each is a requirement-prep recommendation, NOT a confirmed decision):
--   M-22b  PHOTO up to 5 MiB (jpeg, png, webp); DOCUMENT up to 10 MiB (pdf). Changing a limit or an allowed type needs a new forward migration.
--   M-22c  only PHOTO and DOCUMENT. No clinical or consent-document kind (Phase 1E boundary).
--   M-22d  no link tables here: the consuming domains (member photo, employee document) own their link rows when they are built.
--   M-22e  PENDING -> AVAILABLE -> DELETED (soft). Metadata is never physically deleted. DELETED is final.
--   M-22g  quota: the entitlement key files.storage_bytes caps the bytes of non-DELETED files; no such entitlement means no cap.
--   M-22h  no new permission code: the 11-code catalogue is unchanged. The application authorises the caller (Phase 2).
--   M-22a  no storage provider is chosen; the object key is provider-neutral: <tenant_id>/<file id>.
-- Limits (not hidden):
--   * The database holds metadata only. It cannot see the object store: it cannot prove that an object exists, that the checksum matches, or that a
--     signed URL expires. The application confirms the upload and supplies the checksum (PENDING -> AVAILABLE) and reconciles orphans (Phase 2).
--   * The content type is claimed by the client; the database checks it against the allowlist and trusts nothing beyond that.
--   * The database cannot authenticate who reads a file (F-5, application half). Audit of reads is the application's duty; this migration audits
--     metadata changes only.
--   * No link to a Person or employee exists here, so person merge and unmerge are not affected by this table.
--   * The quota check takes a per-tenant advisory lock for the length of the transaction, so concurrent inserts cannot overshoot the cap.
-- The platform operator has no access to this table (it can hold personal data of members and staff).
SET ROLE app_migrator;

-- ---------------------------------------------------------------- file_objects
CREATE TABLE core.file_objects (
  id              uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  kind            text NOT NULL,
  status          text NOT NULL DEFAULT 'PENDING',
  object_key      text NOT NULL,
  original_name   text NOT NULL,
  content_type    text NOT NULL,
  size_bytes      bigint NOT NULL,
  checksum_sha256 text,
  available_at    timestamptz,
  deleted_at      timestamptz,
  delete_reason   text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (object_key),
  CONSTRAINT file_objects_kind_check CHECK (kind IN ('PHOTO','DOCUMENT')),
  CONSTRAINT file_objects_status_check CHECK (status IN ('PENDING','AVAILABLE','DELETED')),
  -- the key is derived, not chosen: it always starts with the tenant and ends with the file id (no path from the client)
  CONSTRAINT file_objects_key_check CHECK (object_key = tenant_id::text || '/' || id::text),
  CONSTRAINT file_objects_name_check CHECK (length(btrim(original_name)) BETWEEN 1 AND 255
                                            AND position('/' IN original_name) = 0 AND position(E'\\' IN original_name) = 0
                                            AND original_name !~ '[[:cntrl:]]'),
  -- written so that an unknown kind violates only file_objects_kind_check (each constraint can then be tested alone)
  CONSTRAINT file_objects_content_type_check CHECK ((kind <> 'PHOTO' OR content_type IN ('image/jpeg','image/png','image/webp'))
                                                    AND (kind <> 'DOCUMENT' OR content_type = 'application/pdf')),
  CONSTRAINT file_objects_size_check CHECK (size_bytes > 0 AND (kind <> 'PHOTO' OR size_bytes <= 5242880) AND (kind <> 'DOCUMENT' OR size_bytes <= 10485760)),
  CONSTRAINT file_objects_checksum_check CHECK (checksum_sha256 IS NULL OR checksum_sha256 ~ '^[0-9a-f]{64}$'),
  -- an AVAILABLE file has a verified checksum and a time; a PENDING one has neither; a DELETED one keeps whatever it had
  CONSTRAINT file_objects_available_check CHECK ((status = 'AVAILABLE') <= (checksum_sha256 IS NOT NULL AND available_at IS NOT NULL)),
  CONSTRAINT file_objects_pending_check CHECK ((status = 'PENDING') <= (checksum_sha256 IS NULL AND available_at IS NULL)),
  CONSTRAINT file_objects_deleted_check CHECK ((status = 'DELETED') = (deleted_at IS NOT NULL)
                                               AND (status = 'DELETED') = (delete_reason IS NOT NULL)
                                               AND (delete_reason IS NULL OR length(btrim(delete_reason)) BETWEEN 3 AND 200))
);
CREATE INDEX file_objects_kind_status_idx ON core.file_objects (tenant_id, kind, status);
CREATE INDEX file_objects_created_idx ON core.file_objects (tenant_id, created_at);

-- ---------------------------------------------------------------- quota helper
CREATE FUNCTION core.file_storage_used() RETURNS bigint
LANGUAGE plpgsql STABLE AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_used bigint;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT coalesce(sum(size_bytes), 0) INTO v_used FROM core.file_objects WHERE tenant_id = v_tenant AND status <> 'DELETED';
  RETURN v_used;
END $$;

-- ---------------------------------------------------------------- guard
CREATE FUNCTION core.file_objects_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_limit bigint;
  v_used bigint;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this file object' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'PENDING' OR NEW.checksum_sha256 IS NOT NULL OR NEW.available_at IS NOT NULL OR NEW.deleted_at IS NOT NULL OR NEW.delete_reason IS NOT NULL THEN
      RAISE EXCEPTION 'a file object is created PENDING, without checksum, availability or deletion data' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    -- the cap, if the subscription has one; the lock serialises concurrent inserts of the same tenant until commit
    PERFORM pg_advisory_xact_lock(hashtextextended('file_objects_quota:' || NEW.tenant_id::text, 0));
    v_limit := core.entitlement_limit('files.storage_bytes');
    IF v_limit IS NOT NULL THEN
      v_used := core.file_storage_used();
      IF v_used + NEW.size_bytes > v_limit THEN
        RAISE EXCEPTION 'the storage quota of this tenant would be exceeded (used %, adding %, limit %)', v_used, NEW.size_bytes, v_limit
          USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    RETURN NEW;
  END IF;
  -- UPDATE: what identifies and describes the object never changes
  IF NEW.kind <> OLD.kind OR NEW.object_key <> OLD.object_key OR NEW.original_name <> OLD.original_name
     OR NEW.content_type <> OLD.content_type OR NEW.size_bytes <> OLD.size_bytes OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'kind, key, name, content type and size of a file object cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'DELETED' THEN
    RAISE EXCEPTION 'a deleted file object is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.available_at IS DISTINCT FROM OLD.available_at OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
    RAISE EXCEPTION 'availability and deletion times are set by the database' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.checksum_sha256 IS NOT NULL AND NEW.checksum_sha256 IS DISTINCT FROM OLD.checksum_sha256 THEN
    RAISE EXCEPTION 'the checksum of a file object is set once and never changes' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'PENDING' AND NEW.status = 'AVAILABLE' THEN
    IF NEW.checksum_sha256 IS NULL THEN
      RAISE EXCEPTION 'a file object becomes AVAILABLE only with the checksum the application verified' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.available_at := now();
  ELSIF NEW.status = 'DELETED' AND OLD.status IN ('PENDING','AVAILABLE') THEN
    IF NEW.checksum_sha256 IS DISTINCT FROM OLD.checksum_sha256 THEN
      RAISE EXCEPTION 'the checksum cannot change while a file object is deleted' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.deleted_at := now();
  ELSIF NEW.status = OLD.status THEN
    IF NEW.checksum_sha256 IS DISTINCT FROM OLD.checksum_sha256 OR NEW.delete_reason IS DISTINCT FROM OLD.delete_reason THEN
      RAISE EXCEPTION 'a file object changes only through a state transition' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  ELSE
    RAISE EXCEPTION 'file object transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER file_objects_guard BEFORE INSERT OR UPDATE ON core.file_objects FOR EACH ROW EXECUTE FUNCTION core.file_objects_guard();
CREATE TRIGGER file_objects_touch BEFORE UPDATE ON core.file_objects FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER file_objects_tenant_immutable BEFORE UPDATE ON core.file_objects FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
-- no physical delete (the runtime has no DELETE grant; this also stops any other role that gets one)
CREATE TRIGGER file_objects_no_delete BEFORE DELETE ON core.file_objects FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER file_objects_audit AFTER INSERT OR UPDATE ON core.file_objects FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('file_object', 'created');

-- ---------------------------------------------------------------- RLS
ALTER TABLE core.file_objects ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.file_objects FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.file_objects FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id());

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.file_objects FROM PUBLIC;
GRANT SELECT, INSERT ON core.file_objects TO app_runtime;
GRANT UPDATE (status, checksum_sha256, delete_reason) ON core.file_objects TO app_runtime;
REVOKE ALL ON FUNCTION core.file_objects_guard(), core.file_storage_used() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.file_storage_used() TO app_runtime;

RESET ROLE;
