-- 0007_core_authorization.sql: Phase 1C dose 1C-2 (D03): permissions, tenant permission ceiling, roles, role permissions,
-- role assignments with scope, assignment branches, approval policy, and the deny-by-default check.
-- Owner decisions (2026-12-01): M-04 an assignment carries a scope (whole tenant or a set of branches), enforced here by the
-- permission check, deny by default; RLS stays at tenant level. M-05 permissions are platform-defined codes `resource.action`,
-- roles are tenant data, six locked system roles, tenants MAY create custom roles in V1 as long as a custom role (a) lives in its
-- own tenant, (b) can never hold a permission outside the ceiling allowed to that tenant, (c) is checked on every request.
-- M-06 sensitive roles need a second, different authorised person to approve the assignment.
-- Not in this dose: department scope (no department entity exists until D18, 1C-5), the first-owner bootstrap of a new tenant,
-- generic maker-checker workflows (1D), application code that calls core.has_permission.
-- Limit that cannot be fixed in SQL: the database checks WHO is named as assigner/approver and what they hold, not that the
-- caller really is that person; the application authenticates the actor.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- permissions (global catalogue, platform-defined, no tenant data)
CREATE TABLE core.permissions (
  code        text PRIMARY KEY,
  description text NOT NULL,
  sensitive   boolean NOT NULL DEFAULT false,
  created_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT permissions_code_check CHECK (code ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),
  CONSTRAINT permissions_description_check CHECK (length(btrim(description)) > 0)
);
-- Day-one catalogue: only what exists in 1C. Each later domain adds its own codes in its own migration.
-- sensitive = a role holding it is a sensitive role (its assignment needs a second approver).
INSERT INTO core.permissions (code, description, sensitive) VALUES
  ('branch.read',            'View branches', false),
  ('branch.manage',          'Create and edit branches', false),
  ('user.read',              'View staff users', false),
  ('user.invite',            'Invite staff users', false),
  ('user.manage',            'Lock, unlock or disable staff users', false),
  ('role.read',              'View roles, their permissions and assignments', false),
  ('role.manage',            'Create and edit custom roles and their permissions', true),
  ('role.assign',            'Propose and revoke assignments of non-sensitive roles', false),
  ('role.assign_sensitive',  'Propose and revoke assignments of sensitive roles', true),
  ('role.approve_sensitive', 'Approve assignments of sensitive roles', true),
  ('audit.read',             'Read the audit log', false);

-- ---------------------------------------------------------------- tenant_permissions (the ceiling; only the platform writes it)
CREATE TABLE core.tenant_permissions (
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  permission_code text NOT NULL REFERENCES core.permissions(code),
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, permission_code)
);

-- ---------------------------------------------------------------- roles
CREATE TABLE core.roles (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  kind        text NOT NULL,
  system_key  text,
  name_ar     text,
  name_en     text,
  sensitive   boolean NOT NULL DEFAULT false,
  archived_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, system_key),
  UNIQUE (tenant_id, name_en),
  UNIQUE (tenant_id, name_ar),
  CONSTRAINT roles_kind_check CHECK (kind IN ('SYSTEM','CUSTOM')),
  CONSTRAINT roles_system_key_check CHECK ((kind = 'SYSTEM') = (system_key IS NOT NULL)),
  CONSTRAINT roles_system_key_vocab_check CHECK (system_key IS NULL OR system_key IN ('owner','branch_manager','reception','trainer','accountant','sales')),
  CONSTRAINT roles_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT roles_system_sensitive_check CHECK (system_key IS NULL OR ((system_key IN ('owner','accountant')) = sensitive))
);

-- ---------------------------------------------------------------- role_permissions (inside the tenant ceiling by foreign key)
CREATE TABLE core.role_permissions (
  tenant_id       uuid NOT NULL REFERENCES core.tenants(id),
  role_id         uuid NOT NULL,
  permission_code text NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, role_id, permission_code),
  FOREIGN KEY (tenant_id, role_id) REFERENCES core.roles (tenant_id, id),
  -- the ceiling: a role can hold a permission only if the tenant is allowed it; lowering the ceiling removes it from roles
  FOREIGN KEY (tenant_id, permission_code) REFERENCES core.tenant_permissions (tenant_id, permission_code) ON DELETE CASCADE
);

-- ---------------------------------------------------------------- role_assignments (staff only; scope fixed at creation)
CREATE TABLE core.role_assignments (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  user_id        uuid NOT NULL,
  principal_type text NOT NULL DEFAULT 'STAFF',
  role_id        uuid NOT NULL,
  scope_kind     text NOT NULL,
  status         text NOT NULL DEFAULT 'PENDING',
  assigned_by    uuid NOT NULL,
  assigned_at    timestamptz NOT NULL DEFAULT now(),
  decided_by     uuid,
  decided_at     timestamptz,
  revoked_by     uuid,
  revoked_at     timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, user_id, principal_type) REFERENCES core.users (tenant_id, id, principal_type),
  FOREIGN KEY (tenant_id, role_id) REFERENCES core.roles (tenant_id, id),
  FOREIGN KEY (tenant_id, assigned_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, decided_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, revoked_by) REFERENCES core.users (tenant_id, id),
  CONSTRAINT role_assignments_principal_check CHECK (principal_type = 'STAFF'),
  CONSTRAINT role_assignments_scope_kind_check CHECK (scope_kind IN ('TENANT','BRANCHES')),
  CONSTRAINT role_assignments_status_check CHECK (status IN ('PENDING','ACTIVE','REJECTED','REVOKED')),
  CONSTRAINT role_assignments_decided_check CHECK ((status = 'PENDING') = (decided_by IS NULL)),
  CONSTRAINT role_assignments_decided_at_check CHECK ((decided_by IS NULL) = (decided_at IS NULL)),
  CONSTRAINT role_assignments_revoked_check CHECK ((status = 'REVOKED') = (revoked_by IS NOT NULL)),
  CONSTRAINT role_assignments_revoked_at_check CHECK ((revoked_by IS NULL) = (revoked_at IS NULL))
);
CREATE INDEX role_assignments_user_idx ON core.role_assignments (tenant_id, user_id, status);
-- one live whole-tenant assignment of a given role to a given user
CREATE UNIQUE INDEX role_assignments_live_tenant_uq ON core.role_assignments (tenant_id, user_id, role_id) WHERE scope_kind = 'TENANT' AND status IN ('PENDING','ACTIVE');

CREATE TABLE core.role_assignment_branches (
  tenant_id     uuid NOT NULL REFERENCES core.tenants(id),
  assignment_id uuid NOT NULL,
  branch_id     uuid NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, assignment_id, branch_id),
  FOREIGN KEY (tenant_id, assignment_id) REFERENCES core.role_assignments (tenant_id, id),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id)
);

-- ---------------------------------------------------------------- approval_policies
-- "an action guarded by action_permission is approved by a different person who holds approver_permission".
-- 1C-2 consumes one row: role.assign_sensitive -> role.approve_sensitive. No row = no sensitive assignment (deny by default).
CREATE TABLE core.approval_policies (
  tenant_id           uuid NOT NULL REFERENCES core.tenants(id),
  action_permission   text NOT NULL REFERENCES core.permissions(code),
  approver_permission text NOT NULL REFERENCES core.permissions(code),
  created_at          timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, action_permission),
  CONSTRAINT approval_policies_distinct_check CHECK (action_permission <> approver_permission)
);

-- ---------------------------------------------------------------- the check (deny by default)
-- True only if the user is an ACTIVE, non-deleted STAFF user with an ACTIVE assignment of a non-archived role that holds the
-- permission, the permission is inside the tenant ceiling, and the scope covers the request. p_branch NULL means a tenant-level
-- action: only a whole-tenant assignment satisfies it. A branch that is not in the caller's tenant is never covered.
-- SECURITY INVOKER: RLS applies; it needs a tenant context and raises without one.
CREATE FUNCTION core.has_permission(p_user uuid, p_permission text, p_branch uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_user IS NULL OR p_permission IS NULL THEN
    RETURN false;
  END IF;
  IF p_branch IS NOT NULL AND NOT EXISTS (SELECT 1 FROM core.branches b WHERE b.tenant_id = v_tenant AND b.id = p_branch) THEN
    RETURN false;
  END IF;
  SELECT EXISTS (
    SELECT 1
      FROM core.users u
      JOIN core.role_assignments ra ON ra.tenant_id = u.tenant_id AND ra.user_id = u.id
      JOIN core.roles r             ON r.tenant_id = ra.tenant_id AND r.id = ra.role_id
      JOIN core.role_permissions rp ON rp.tenant_id = r.tenant_id AND rp.role_id = r.id
      JOIN core.tenant_permissions tp ON tp.tenant_id = rp.tenant_id AND tp.permission_code = rp.permission_code
     WHERE u.tenant_id = v_tenant AND u.id = p_user
       AND u.principal_type = 'STAFF' AND u.status = 'ACTIVE' AND u.deleted_at IS NULL
       AND ra.status = 'ACTIVE'
       AND r.archived_at IS NULL
       AND rp.permission_code = p_permission
       AND ( ra.scope_kind = 'TENANT'
             OR ( p_branch IS NOT NULL AND ra.scope_kind = 'BRANCHES'
                  AND EXISTS (SELECT 1 FROM core.role_assignment_branches rb
                               WHERE rb.tenant_id = ra.tenant_id AND rb.assignment_id = ra.id AND rb.branch_id = p_branch) ) )
  ) INTO v_ok;
  RETURN v_ok;
END $$;

-- Does p_user hold p_permission over the whole scope of one assignment? Whole-tenant assignment: a tenant-level grant is needed.
-- Branch assignment: every branch of it must be covered, and it must have at least one branch.
CREATE FUNCTION core.holds_for_assignment(p_user uuid, p_permission text, p_assignment uuid)
RETURNS boolean
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
  v_branch uuid;
  v_n integer := 0;
BEGIN
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = core.current_tenant_id() AND id = p_assignment;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  IF a.scope_kind = 'TENANT' THEN
    RETURN core.has_permission(p_user, p_permission, NULL);
  END IF;
  FOR v_branch IN SELECT branch_id FROM core.role_assignment_branches WHERE tenant_id = a.tenant_id AND assignment_id = a.id LOOP
    v_n := v_n + 1;
    IF NOT core.has_permission(p_user, p_permission, v_branch) THEN
      RETURN false;
    END IF;
  END LOOP;
  RETURN v_n > 0;
END $$;

-- ---------------------------------------------------------------- guards (invariants live in triggers, so no caller can skip them)
-- roles: kind, system_key and sensitive never change after creation
CREATE FUNCTION core.roles_immutable() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.kind <> OLD.kind OR NEW.system_key IS DISTINCT FROM OLD.system_key OR NEW.sensitive <> OLD.sensitive THEN
    RAISE EXCEPTION 'role kind, system_key and sensitive cannot change after creation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- role_permissions: a sensitive permission may only be added to a sensitive role; an archived role takes no change
CREATE FUNCTION core.role_permissions_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  r core.roles%ROWTYPE;
  p core.permissions%ROWTYPE;
BEGIN
  SELECT * INTO r FROM core.roles WHERE tenant_id = NEW.tenant_id AND id = NEW.role_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'role not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  SELECT * INTO p FROM core.permissions WHERE code = NEW.permission_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown permission %', NEW.permission_code USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF r.archived_at IS NOT NULL THEN
    RAISE EXCEPTION 'role is archived' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF p.sensitive AND NOT r.sensitive THEN
    RAISE EXCEPTION 'permission % is sensitive; the role is not a sensitive role', NEW.permission_code USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- branches of an assignment can be added only while it is PENDING and has BRANCHES scope
CREATE FUNCTION core.role_assignment_branches_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
BEGIN
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'assignment not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF a.status <> 'PENDING' OR a.scope_kind <> 'BRANCHES' THEN
    RAISE EXCEPTION 'branches can be added only to a PENDING assignment with BRANCHES scope' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- role_assignments lifecycle: PENDING -> ACTIVE | REJECTED, ACTIVE -> REVOKED, nothing else. The transition that grants power
-- (ACTIVE) re-checks everything at that moment. Sensitive roles: three different people (assigner, approver, assignee) and an
-- approval policy row must exist. Revoking the last whole-tenant owner is refused.
CREATE FUNCTION core.role_assignments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  r core.roles%ROWTYPE;
  v_assign_perm text;
  v_approver_perm text;
  v_n integer;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this assignment' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO r FROM core.roles WHERE tenant_id = NEW.tenant_id AND id = NEW.role_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'role not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  v_assign_perm := CASE WHEN r.sensitive THEN 'role.assign_sensitive' ELSE 'role.assign' END;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'PENDING' THEN
      RAISE EXCEPTION 'a role assignment is created PENDING' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF r.archived_at IS NOT NULL THEN
      RAISE EXCEPTION 'role is archived' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.user_id <> OLD.user_id OR NEW.role_id <> OLD.role_id OR NEW.scope_kind <> OLD.scope_kind
     OR NEW.assigned_by <> OLD.assigned_by OR NEW.assigned_at <> OLD.assigned_at THEN
    RAISE EXCEPTION 'who, what, scope and proposer of an assignment cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = OLD.status THEN
    IF NEW.decided_by IS DISTINCT FROM OLD.decided_by OR NEW.decided_at IS DISTINCT FROM OLD.decided_at
       OR NEW.revoked_by IS DISTINCT FROM OLD.revoked_by OR NEW.revoked_at IS DISTINCT FROM OLD.revoked_at THEN
      RAISE EXCEPTION 'decision and revocation fields change only together with a status transition' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'PENDING' AND NEW.status = 'ACTIVE' THEN
    IF r.archived_at IS NOT NULL THEN
      RAISE EXCEPTION 'role is archived' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.scope_kind = 'BRANCHES' THEN
      SELECT count(*) INTO v_n FROM core.role_assignment_branches WHERE tenant_id = NEW.tenant_id AND assignment_id = NEW.id;
      IF v_n = 0 THEN
        RAISE EXCEPTION 'a BRANCHES assignment needs at least one branch' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    IF NOT core.holds_for_assignment(NEW.assigned_by, v_assign_perm, NEW.id) THEN
      RAISE EXCEPTION 'the proposer does not hold % over this scope', v_assign_perm USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF r.sensitive THEN
      SELECT approver_permission INTO v_approver_perm FROM core.approval_policies
       WHERE tenant_id = NEW.tenant_id AND action_permission = 'role.assign_sensitive';
      IF NOT FOUND THEN
        RAISE EXCEPTION 'no approval policy for sensitive assignments in this tenant' USING ERRCODE = 'insufficient_privilege';
      END IF;
      IF NEW.decided_by = NEW.assigned_by OR NEW.decided_by = NEW.user_id OR NEW.assigned_by = NEW.user_id THEN
        RAISE EXCEPTION 'a sensitive assignment needs three different people: proposer, approver and assignee' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      IF NOT core.holds_for_assignment(NEW.decided_by, v_approver_perm, NEW.id) THEN
        RAISE EXCEPTION 'the approver does not hold % over this scope', v_approver_perm USING ERRCODE = 'insufficient_privilege';
      END IF;
    ELSE
      IF NOT core.holds_for_assignment(NEW.decided_by, 'role.assign', NEW.id) THEN
        RAISE EXCEPTION 'the approver does not hold role.assign over this scope' USING ERRCODE = 'insufficient_privilege';
      END IF;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'PENDING' AND NEW.status = 'REJECTED' THEN
    IF NEW.decided_by <> NEW.assigned_by THEN
      IF r.sensitive THEN
        SELECT approver_permission INTO v_approver_perm FROM core.approval_policies
         WHERE tenant_id = NEW.tenant_id AND action_permission = 'role.assign_sensitive';
        IF NOT FOUND OR NOT core.holds_for_assignment(NEW.decided_by, v_approver_perm, NEW.id) THEN
          RAISE EXCEPTION 'only the proposer or an approver may reject' USING ERRCODE = 'insufficient_privilege';
        END IF;
      ELSIF NOT core.holds_for_assignment(NEW.decided_by, 'role.assign', NEW.id) THEN
        RAISE EXCEPTION 'only the proposer or someone holding role.assign may reject' USING ERRCODE = 'insufficient_privilege';
      END IF;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'ACTIVE' AND NEW.status = 'REVOKED' THEN
    IF NOT core.holds_for_assignment(NEW.revoked_by, v_assign_perm, NEW.id) THEN
      RAISE EXCEPTION 'the revoker does not hold % over this scope', v_assign_perm USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF r.system_key = 'owner' AND NEW.scope_kind = 'TENANT' THEN
      -- serialise concurrent owner revocations of one tenant (READ COMMITTED: the count below then sees the other commit)
      PERFORM pg_advisory_xact_lock(hashtextextended('last-owner:' || NEW.tenant_id::text, 0));
      SELECT count(*) INTO v_n
        FROM core.role_assignments ra JOIN core.users u ON u.tenant_id = ra.tenant_id AND u.id = ra.user_id
       WHERE ra.tenant_id = NEW.tenant_id AND ra.role_id = NEW.role_id AND ra.scope_kind = 'TENANT'
         AND ra.status = 'ACTIVE' AND ra.id <> NEW.id AND u.status = 'ACTIVE' AND u.deleted_at IS NULL;
      IF v_n = 0 THEN
        RAISE EXCEPTION 'cannot revoke the last active whole-tenant owner' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
END $$;

-- ---------------------------------------------------------------- triggers
CREATE TRIGGER roles_touch BEFORE UPDATE ON core.roles FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER role_assignments_touch BEFORE UPDATE ON core.role_assignments FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER tenant_permissions_tenant_immutable BEFORE UPDATE ON core.tenant_permissions FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER roles_tenant_immutable BEFORE UPDATE ON core.roles FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER role_permissions_tenant_immutable BEFORE UPDATE ON core.role_permissions FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER role_assignments_tenant_immutable BEFORE UPDATE ON core.role_assignments FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER role_assignment_branches_tenant_immutable BEFORE UPDATE ON core.role_assignment_branches FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER approval_policies_tenant_immutable BEFORE UPDATE ON core.approval_policies FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER roles_immutable_fields BEFORE UPDATE ON core.roles FOR EACH ROW EXECUTE FUNCTION core.roles_immutable();
CREATE TRIGGER role_permissions_guard BEFORE INSERT ON core.role_permissions FOR EACH ROW EXECUTE FUNCTION core.role_permissions_guard();
CREATE TRIGGER role_assignment_branches_guard BEFORE INSERT ON core.role_assignment_branches FOR EACH ROW EXECUTE FUNCTION core.role_assignment_branches_guard();
CREATE TRIGGER role_assignments_guard BEFORE INSERT OR UPDATE ON core.role_assignments FOR EACH ROW EXECUTE FUNCTION core.role_assignments_guard();

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['tenant_permissions','roles','role_permissions','role_assignments','role_assignment_branches','approval_policies'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;
-- system roles are locked for the tenant: RESTRICTIVE policies are ANDed with tenant_isolation, so a tenant can read them
-- but only the platform (below) can create or change them or their permission sets
CREATE POLICY system_roles_locked_insert ON core.roles AS RESTRICTIVE FOR INSERT TO app_runtime WITH CHECK (kind = 'CUSTOM');
CREATE POLICY system_roles_locked_update ON core.roles AS RESTRICTIVE FOR UPDATE TO app_runtime USING (kind = 'CUSTOM') WITH CHECK (kind = 'CUSTOM');
CREATE POLICY system_roles_locked_insert ON core.role_permissions AS RESTRICTIVE FOR INSERT TO app_runtime
  WITH CHECK (EXISTS (SELECT 1 FROM core.roles r WHERE r.tenant_id = role_permissions.tenant_id AND r.id = role_permissions.role_id AND r.kind = 'CUSTOM'));
CREATE POLICY system_roles_locked_delete ON core.role_permissions AS RESTRICTIVE FOR DELETE TO app_runtime
  USING (EXISTS (SELECT 1 FROM core.roles r WHERE r.tenant_id = role_permissions.tenant_id AND r.id = role_permissions.role_id AND r.kind = 'CUSTOM'));
-- the platform operator provisions the ceiling, the system roles and the approval policy, and may read assignments
CREATE POLICY platform_admin_all ON core.tenant_permissions FOR ALL TO platform_admin USING (true) WITH CHECK (true);
CREATE POLICY platform_admin_all ON core.roles FOR ALL TO platform_admin USING (true) WITH CHECK (true);
CREATE POLICY platform_admin_all ON core.role_permissions FOR ALL TO platform_admin USING (true) WITH CHECK (true);
CREATE POLICY platform_admin_all ON core.approval_policies FOR ALL TO platform_admin USING (true) WITH CHECK (true);
CREATE POLICY platform_admin_read ON core.role_assignments FOR SELECT TO platform_admin USING (true);
CREATE POLICY platform_admin_read ON core.role_assignment_branches FOR SELECT TO platform_admin USING (true);

-- ---------------------------------------------------------------- provisioning of the six locked system roles (platform_admin runs it)
-- Inserts the roles, their permissions limited to the tenant ceiling, and the default approval policy. Safe to run again.
-- The permission sets below are the author's proposal for the day-one catalogue; later domains extend them in their own migrations.
CREATE FUNCTION core.seed_system_roles(p_tenant uuid) RETURNS void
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
    JOIN (SELECT 'owner' AS system_key, code FROM core.permissions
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

-- ---------------------------------------------------------------- grants (nothing to PUBLIC; the ceiling, system roles and policy are read-only for the runtime)
REVOKE ALL ON core.permissions, core.tenant_permissions, core.roles, core.role_permissions, core.role_assignments, core.role_assignment_branches, core.approval_policies FROM PUBLIC;
GRANT SELECT ON core.permissions TO app_runtime, platform_admin;
GRANT SELECT ON core.tenant_permissions, core.approval_policies TO app_runtime;
GRANT SELECT, INSERT ON core.roles TO app_runtime;
GRANT UPDATE (name_ar, name_en, archived_at) ON core.roles TO app_runtime;
GRANT SELECT, INSERT, DELETE ON core.role_permissions TO app_runtime;
GRANT SELECT, INSERT ON core.role_assignments, core.role_assignment_branches TO app_runtime;
GRANT UPDATE (status, decided_by, decided_at, revoked_by, revoked_at) ON core.role_assignments TO app_runtime;
GRANT SELECT, INSERT, DELETE ON core.tenant_permissions, core.approval_policies TO platform_admin;
GRANT SELECT, INSERT, UPDATE ON core.roles TO platform_admin;
GRANT SELECT, INSERT, DELETE ON core.role_permissions TO platform_admin;
GRANT SELECT ON core.role_assignments, core.role_assignment_branches TO platform_admin;
REVOKE ALL ON FUNCTION core.has_permission(uuid, text, uuid), core.holds_for_assignment(uuid, text, uuid), core.seed_system_roles(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.has_permission(uuid, text, uuid), core.holds_for_assignment(uuid, text, uuid) TO app_runtime;
GRANT EXECUTE ON FUNCTION core.seed_system_roles(uuid) TO platform_admin;

RESET ROLE;
