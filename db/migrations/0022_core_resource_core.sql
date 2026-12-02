-- 0022_core_resource_core.sql: Phase 1C dose 1C-6 (D24 Resource core, CC-02 / CC-03), owner authorisation of 2026-12-03 ("ابدا في 1c-6", D-6 still open).
-- Built here (forward only; 0001 to 0021 are untouched):
--   btree_gist (schema public)  needed by the exclusion constraint below (D-6: host verification still OPEN, CI is the proof of this run)
--   core.resources              a bookable thing of one branch (room, zone, court, pool, other); optional parent in the same branch; no capacity column (17a)
--   core.resource_holds         a time slot taken on a resource; an ACTIVE hold never overlaps another ACTIVE hold of the same resource (EXCLUDE USING gist)
--   permission resource.hold.release (D-17), assigned to NO system role; the permission-code format now allows one more segment
-- Decisions (owner, 2026-12-03): D-16 option A (a hold needs the resource AND every ancestor ACTIVE); D-17 yes; D-18 hold creation is a direct insert under a
-- verified actor with the standard audit triggers (no second SECURITY DEFINER function); 17a no capacity column; M-14 no LOCKER type.
-- Deviations from the pre-execution plan (stated, not hidden):
--   * D-14 asked for a SECURITY DEFINER release function. A definer runs as app_migrator, which has no row policy on the role tables, so it cannot call
--     core.has_permission (SECURITY INVOKER, row security applies). The release is therefore a guarded UPDATE by the runtime role (column grant on
--     status, released_at, release_reason). The guard requires the verified actor, the release permission in the resource's branch, the reason format,
--     and allows only ACTIVE to RELEASED. No new definer function: the S05 pin stays at six.
--   * The security audit rows are written by the existing core.person_operation_audit() trigger function (label resource / resource_hold), so the action of a
--     release is security.resource_hold.released (the plan wrote .release). Reason, resource and branch are in the ordinary audit row written by
--     core.resource_audit_detail() in the same transaction.
--   * parent_id is immutable (section 3 of the plan wins over the reparent tests of sections 6 and 9): no cycle can ever form, no reparent test exists.
--   * Like the other 1C tables, the platform operator has no access to resources or holds.
-- Limits (not hidden):
--   * Hold creation needs a verified actor but no permission (no code exists for it, D-18): a runtime session of the tenant can take a free slot.
--   * Parent and child hold independently: the exclusion compares resource_id for equality only. A hold on a pool does not stop a hold on one of its lanes.
--     That conflict belongs to D13 (1E).
--   * Release by any verified actor holding resource.hold.release in the branch; the hold carries no owner, so the database cannot tell whose hold it is.
--   * Resource operations are not to be enabled in a real environment before the actor issuer exists (F-5 application half is open).
SET ROLE app_migrator;

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;

-- ---------------------------------------------------------------- permission catalogue (D-17)
-- One more segment is allowed so that the code can be resource.hold.release; every existing code keeps matching.
ALTER TABLE core.permissions DROP CONSTRAINT permissions_code_check;
ALTER TABLE core.permissions ADD CONSTRAINT permissions_code_check CHECK (code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){1,2}$');
INSERT INTO core.permissions (code, description, sensitive) VALUES
  ('resource.hold.release', 'Release an active hold on a resource of the branch (the hold carries no owner)', false);

-- The owner role keeps receiving every code of the tenant ceiling except the two that are granted only by an explicit role_permissions row.
CREATE OR REPLACE FUNCTION core.seed_system_roles(p_tenant uuid) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO core.roles (tenant_id, kind, system_key, name_ar, name_en, sensitive) VALUES
    (p_tenant, 'SYSTEM', 'owner',          'المالك',     'Owner',          true),
    (p_tenant, 'SYSTEM', 'branch_manager', 'مدير الفرع', 'Branch manager', false),
    (p_tenant, 'SYSTEM', 'reception',      'الاستقبال',  'Reception',      false),
    (p_tenant, 'SYSTEM', 'trainer',        'المدرب',     'Trainer',        false),
    (p_tenant, 'SYSTEM', 'accountant',     'المحاسب',    'Accountant',     true),
    (p_tenant, 'SYSTEM', 'sales',          'المبيعات',   'Sales',          false)
  ON CONFLICT (tenant_id, system_key) DO NOTHING;

  INSERT INTO core.role_permissions (tenant_id, role_id, permission_code)
  SELECT r.tenant_id, r.id, m.code
    FROM core.roles r
    JOIN (SELECT 'owner' AS system_key, code FROM core.permissions WHERE code NOT IN ('person.merge', 'resource.hold.release')
          UNION ALL SELECT 'branch_manager', unnest(ARRAY['branch.read','user.read','user.invite','role.read','role.assign','audit.read'])
          UNION ALL SELECT 'reception',      unnest(ARRAY['branch.read','user.read'])
          UNION ALL SELECT 'trainer',        unnest(ARRAY['branch.read'])
          UNION ALL SELECT 'accountant',     unnest(ARRAY['branch.read','audit.read'])
          UNION ALL SELECT 'sales',          unnest(ARRAY['branch.read'])) m ON m.system_key = r.system_key
    JOIN core.tenant_permissions tp ON tp.tenant_id = r.tenant_id AND tp.permission_code = m.code
   WHERE r.tenant_id = p_tenant AND r.kind = 'SYSTEM'
  ON CONFLICT DO NOTHING;

  INSERT INTO core.approval_policies (tenant_id, action_permission, approver_permission)
  VALUES (p_tenant, 'role.assign_sensitive', 'role.approve_sensitive')
  ON CONFLICT DO NOTHING;
END $$;

-- ---------------------------------------------------------------- resources
CREATE TABLE core.resources (
  id            uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id     uuid NOT NULL REFERENCES core.tenants(id),
  branch_id     uuid NOT NULL,
  parent_id     uuid,
  resource_type text NOT NULL,
  code          text NOT NULL,
  name_ar       text,
  name_en       text,
  status        text NOT NULL DEFAULT 'ACTIVE',
  archived_at   timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, branch_id, code),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id),
  FOREIGN KEY (tenant_id, parent_id) REFERENCES core.resources (tenant_id, id),
  CONSTRAINT resources_type_check CHECK (resource_type IN ('ROOM','ZONE','COURT','POOL','OTHER')),
  CONSTRAINT resources_code_check CHECK (code ~ '^[A-Z0-9_-]{1,32}$'),
  CONSTRAINT resources_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT resources_status_check CHECK (status IN ('ACTIVE','INACTIVE','ARCHIVED')),
  CONSTRAINT resources_archived_check CHECK ((status = 'ARCHIVED') = (archived_at IS NOT NULL)),
  CONSTRAINT resources_parent_check CHECK (parent_id IS DISTINCT FROM id)
);
CREATE INDEX resources_branch_idx ON core.resources (tenant_id, branch_id, status);
CREATE INDEX resources_parent_idx ON core.resources (tenant_id, parent_id) WHERE parent_id IS NOT NULL;

-- ---------------------------------------------------------------- resource_holds
CREATE TABLE core.resource_holds (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  resource_id    uuid NOT NULL,
  starts_at      timestamptz NOT NULL,
  ends_at        timestamptz NOT NULL,
  status         text NOT NULL DEFAULT 'ACTIVE',
  released_at    timestamptz,
  release_reason text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, resource_id) REFERENCES core.resources (tenant_id, id),
  CONSTRAINT resource_holds_range_check CHECK (isfinite(starts_at) AND isfinite(ends_at) AND ends_at > starts_at),
  CONSTRAINT resource_holds_status_check CHECK (status IN ('ACTIVE','RELEASED')),
  CONSTRAINT resource_holds_release_check CHECK ((status = 'RELEASED') = (released_at IS NOT NULL) AND (status = 'RELEASED') = (release_reason IS NOT NULL)),
  CONSTRAINT resource_holds_reason_check CHECK (release_reason IS NULL OR release_reason ~ '^[A-Z_]{3,40}$'),
  CONSTRAINT resource_holds_no_overlap EXCLUDE USING gist (resource_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'ACTIVE')
);
CREATE INDEX resource_holds_resource_idx ON core.resource_holds (tenant_id, resource_id, ends_at) WHERE status = 'ACTIVE';

-- ---------------------------------------------------------------- guards
-- Every guard needs the tenant context of the row and (D-15) a verified actor; only app_migrator (maintenance, migrations) is exempt.
CREATE FUNCTION core.resource_require_actor(p_what text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF current_user <> 'app_migrator' AND core.current_actor_id() IS NULL THEN
    RAISE EXCEPTION 'a verified actor is required to %', p_what USING ERRCODE = 'insufficient_privilege';
  END IF;
END $$;

-- The resource and every ancestor, ids only (parent_id is immutable, so the chain cannot change under us and cannot contain a cycle).
CREATE FUNCTION core.resource_chain(p_tenant uuid, p_resource uuid) RETURNS uuid[]
LANGUAGE sql STABLE AS $$
  WITH RECURSIVE chain(id, parent_id) AS (
    SELECT r.id, r.parent_id FROM core.resources r WHERE r.tenant_id = p_tenant AND r.id = p_resource
    UNION ALL
    SELECT r.id, r.parent_id FROM core.resources r JOIN chain c ON r.tenant_id = p_tenant AND r.id = c.parent_id
  )
  SELECT coalesce(array_agg(id), ARRAY[]::uuid[]) FROM chain
$$;

CREATE FUNCTION core.resources_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  b core.branches%ROWTYPE;
  p core.resources%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this resource' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.resource_require_actor('create or change a resource');
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a resource is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT * INTO b FROM core.branches WHERE tenant_id = NEW.tenant_id AND id = NEW.branch_id;
    IF NOT FOUND OR b.status <> 'ACTIVE' OR b.deleted_at IS NOT NULL THEN
      RAISE EXCEPTION 'the branch of a resource must be an ACTIVE branch of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.parent_id IS NOT NULL THEN
      SELECT * INTO p FROM core.resources WHERE tenant_id = NEW.tenant_id AND id = NEW.parent_id FOR SHARE;
      IF NOT FOUND OR p.status <> 'ACTIVE' THEN
        RAISE EXCEPTION 'the parent resource must be an ACTIVE resource of this tenant' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      IF p.branch_id <> NEW.branch_id THEN
        RAISE EXCEPTION 'a resource and its parent belong to the same branch' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.code <> OLD.code OR NEW.branch_id <> OLD.branch_id OR NEW.parent_id IS DISTINCT FROM OLD.parent_id OR NEW.resource_type <> OLD.resource_type THEN
    RAISE EXCEPTION 'code, type, branch and parent of a resource cannot change; archive it and create another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ARCHIVED' AND (NEW.status <> 'ARCHIVED' OR NEW.archived_at IS DISTINCT FROM OLD.archived_at
                                  OR NEW.name_ar IS DISTINCT FROM OLD.name_ar OR NEW.name_en IS DISTINCT FROM OLD.name_en) THEN
    RAISE EXCEPTION 'an archived resource is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ACTIVE' AND NEW.status IN ('INACTIVE', 'ARCHIVED') OR OLD.status = 'INACTIVE' AND NEW.status = 'ARCHIVED' THEN
    IF NEW.status = 'ARCHIVED' THEN
      NEW.archived_at := coalesce(NEW.archived_at, now());
    END IF;
    -- INV-H: no future ACTIVE hold may sit on this resource or on any descendant of it. The row is already locked by this UPDATE, and a hold insert
    -- share-locks the resource and every ancestor before it checks their status, so one of the two sees the other.
    IF EXISTS (
      WITH RECURSIVE sub(id) AS (
        SELECT NEW.id
        UNION ALL
        SELECT c.id FROM core.resources c JOIN sub s ON c.tenant_id = NEW.tenant_id AND c.parent_id = s.id
      )
      SELECT 1 FROM core.resource_holds h JOIN sub ON h.resource_id = sub.id
       WHERE h.tenant_id = NEW.tenant_id AND h.status = 'ACTIVE' AND h.ends_at > now()
    ) THEN
      RAISE EXCEPTION 'a resource with a future ACTIVE hold (itself or a descendant) cannot be made % ', NEW.status USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.resource_holds_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ids uuid[];
  v_bad int;
  v_branch uuid;
  v_actor uuid;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this hold' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'INSERT' THEN
    PERFORM core.resource_require_actor('take a hold');
    IF NEW.status <> 'ACTIVE' OR NEW.released_at IS NOT NULL OR NEW.release_reason IS NOT NULL THEN
      RAISE EXCEPTION 'a hold is created ACTIVE with no release fields' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    -- Lock protocol: the resource and every ancestor FOR SHARE (ordered by id), then re-check ACTIVE after the locks are granted.
    -- FOR SHARE and not the foreign key's FOR KEY SHARE: only the former conflicts with a status update.
    v_ids := core.resource_chain(NEW.tenant_id, NEW.resource_id);
    IF array_length(v_ids, 1) IS NULL THEN
      RAISE EXCEPTION 'the resource of a hold must exist in this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    PERFORM 1 FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = ANY (v_ids) ORDER BY r.id FOR SHARE;
    SELECT count(*) INTO v_bad FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = ANY (v_ids) AND r.status <> 'ACTIVE';
    IF v_bad > 0 THEN
      RAISE EXCEPTION 'a hold needs the resource and every ancestor to be ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  -- UPDATE: the only change allowed is ACTIVE to RELEASED, with reason, by a verified actor holding the release permission in the resource's branch.
  IF NEW.tenant_id <> OLD.tenant_id OR NEW.resource_id <> OLD.resource_id OR NEW.starts_at <> OLD.starts_at OR NEW.ends_at <> OLD.ends_at THEN
    RAISE EXCEPTION 'tenant, resource and time range of a hold cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'RELEASED' THEN
    RAISE EXCEPTION 'the hold is already released' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status <> 'RELEASED' THEN
    RAISE EXCEPTION 'a hold can only move from ACTIVE to RELEASED' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  PERFORM core.resource_require_actor('release a hold');
  PERFORM 1 FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = NEW.resource_id FOR SHARE;
  SELECT r.branch_id INTO v_branch FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = NEW.resource_id;
  IF current_user <> 'app_migrator' THEN
    v_actor := core.current_actor_id();
    IF NOT core.has_permission(v_actor, 'resource.hold.release', v_branch) THEN
      RAISE EXCEPTION 'the actor lacks resource.hold.release in the branch of this resource' USING ERRCODE = 'insufficient_privilege';
    END IF;
  END IF;
  NEW.released_at := now();
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- ordinary audit row with the detail the security row does not carry
CREATE FUNCTION core.resource_audit_detail() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_actor uuid := core.current_actor_id();
  v_branch uuid;
  v_action text;
  v_details jsonb;
BEGIN
  IF TG_TABLE_NAME = 'resources' THEN
    v_branch := NEW.branch_id;
    v_action := CASE WHEN TG_OP = 'INSERT' THEN 'resource.create' WHEN NEW.status IS DISTINCT FROM OLD.status THEN 'resource.status_change' ELSE 'resource.update' END;
    v_details := jsonb_build_object('from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, 'to_status', NEW.status,
                                    'resource_type', NEW.resource_type, 'code', NEW.code, 'parent_id', NEW.parent_id);
  ELSE
    SELECT r.branch_id INTO v_branch FROM core.resources r WHERE r.tenant_id = NEW.tenant_id AND r.id = NEW.resource_id;
    v_action := CASE WHEN TG_OP = 'INSERT' THEN 'resource_hold.create' ELSE 'resource_hold.release' END;
    v_details := jsonb_build_object('resource_id', NEW.resource_id, 'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                                    'to_status', NEW.status, 'starts_at', NEW.starts_at, 'ends_at', NEW.ends_at, 'reason', NEW.release_reason);
  END IF;
  INSERT INTO core.audit_log (tenant_id, branch_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, v_branch, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action,
            CASE WHEN TG_TABLE_NAME = 'resources' THEN 'resource' ELSE 'resource_hold' END, NEW.id, v_details);
  RETURN NULL;
END $$;

-- ---------------------------------------------------------------- triggers
CREATE TRIGGER resources_guard BEFORE INSERT OR UPDATE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.resources_guard();
CREATE TRIGGER resource_holds_guard BEFORE INSERT OR UPDATE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.resource_holds_guard();
CREATE TRIGGER resources_touch BEFORE UPDATE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER resource_holds_touch BEFORE UPDATE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER resources_tenant_immutable BEFORE UPDATE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER resource_holds_tenant_immutable BEFORE UPDATE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER resources_no_delete BEFORE DELETE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER resource_holds_no_delete BEFORE DELETE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER resources_audit AFTER INSERT OR UPDATE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('resource', 'created');
CREATE TRIGGER resource_holds_audit AFTER INSERT OR UPDATE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('resource_hold', 'created');
CREATE TRIGGER resources_audit_detail AFTER INSERT OR UPDATE ON core.resources FOR EACH ROW EXECUTE FUNCTION core.resource_audit_detail();
CREATE TRIGGER resource_holds_audit_detail AFTER INSERT OR UPDATE ON core.resource_holds FOR EACH ROW EXECUTE FUNCTION core.resource_audit_detail();

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['resources','resource_holds'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.resources, core.resource_holds FROM PUBLIC;
GRANT SELECT, INSERT ON core.resources, core.resource_holds TO app_runtime;
GRANT UPDATE (name_ar, name_en, status, archived_at) ON core.resources TO app_runtime;
GRANT UPDATE (status, released_at, release_reason) ON core.resource_holds TO app_runtime;
REVOKE ALL ON FUNCTION core.resource_require_actor(text), core.resource_chain(uuid, uuid), core.resources_guard(), core.resource_holds_guard(),
  core.resource_audit_detail() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.resource_require_actor(text), core.resource_chain(uuid, uuid) TO app_runtime;

RESET ROLE;
