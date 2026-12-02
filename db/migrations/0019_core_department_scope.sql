-- 0019_core_department_scope.sql: Phase 1C dose 1C-5, decision D-1 of the owner (2026-12-02 02:15).
-- A role assignment may now carry the scope DEPARTMENT: a set of departments (core.departments, 0018). This closes the postponement written
-- in 0007 ("department scope ... until D18"). Forward only; 0007, 0008 and 0010 are untouched.
-- Rules:
--   * deny by default. core.has_permission(user, permission, branch) of 0007 is NOT changed and never matches a DEPARTMENT assignment: a
--     department scope does not grant a tenant-level or a branch-level action. The new core.has_permission_in_department() answers
--     department-level questions only.
--   * who covers a department: a whole-tenant assignment; a BRANCHES assignment that lists the department's branch (a department with no
--     branch is tenant-wide and is NOT covered by a branch assignment); a DEPARTMENT assignment that lists exactly this department.
--     No inheritance down the department tree in V1 (a parent does not cover its children).
--   * the tenant and branch boundary of an assignment: the proposer, the approver and the revoker must each hold the needed permission
--     over EVERY department of the assignment (core.holds_for_assignment), so nobody can hand out a department scope outside their own
--     authority; a department of another tenant cannot be named (composite foreign key + RLS).
--   * a sensitive role (owner, accountant, any role flagged sensitive) cannot be given with DEPARTMENT scope: sensitive power is tenant-wide
--     or branch-wide only.
--   * the departments of an assignment are fixed while it is PENDING and cannot change afterwards (the runtime has no UPDATE or DELETE).
-- Limits: a department archived later keeps its assignments readable and revocable but the application must stop using it; the user to
-- employee link does not exist (D-2), so "the user works in that department" is not checked by the database.
SET ROLE app_migrator;

ALTER TABLE core.role_assignments DROP CONSTRAINT role_assignments_scope_kind_check;
ALTER TABLE core.role_assignments ADD CONSTRAINT role_assignments_scope_kind_check CHECK (scope_kind IN ('TENANT','BRANCHES','DEPARTMENT'));

CREATE TABLE core.role_assignment_departments (
  tenant_id     uuid NOT NULL REFERENCES core.tenants(id),
  assignment_id uuid NOT NULL,
  department_id uuid NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, assignment_id, department_id),
  FOREIGN KEY (tenant_id, assignment_id) REFERENCES core.role_assignments (tenant_id, id),
  FOREIGN KEY (tenant_id, department_id) REFERENCES core.departments (tenant_id, id)
);

-- departments can be added only to a PENDING DEPARTMENT-scope assignment, and only ACTIVE departments
CREATE FUNCTION core.role_assignment_departments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
  d core.departments%ROWTYPE;
BEGIN
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'assignment not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF a.status <> 'PENDING' OR a.scope_kind <> 'DEPARTMENT' THEN
    RAISE EXCEPTION 'departments can be added only to a PENDING assignment with DEPARTMENT scope' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  SELECT * INTO d FROM core.departments WHERE tenant_id = NEW.tenant_id AND id = NEW.department_id;
  IF NOT FOUND OR d.status <> 'ACTIVE' THEN
    RAISE EXCEPTION 'only an ACTIVE department of this tenant can be named' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER role_assignment_departments_guard BEFORE INSERT ON core.role_assignment_departments FOR EACH ROW EXECUTE FUNCTION core.role_assignment_departments_guard();
CREATE TRIGGER role_assignment_departments_tenant_immutable BEFORE UPDATE ON core.role_assignment_departments FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();

-- the department-level permission check. Same conditions as core.has_permission (ACTIVE staff user, ACTIVE assignment, non-archived role,
-- permission inside the tenant ceiling); only the scope test differs. The department must exist in the caller's tenant (an archived one
-- is still answered, as a closed branch is: the domain decides whether an archived department may be used).
CREATE FUNCTION core.has_permission_in_department(p_user uuid, p_permission text, p_department uuid)
RETURNS boolean
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  d core.departments%ROWTYPE;
  v_ok boolean;
BEGIN
  IF v_tenant IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_user IS NULL OR p_permission IS NULL OR p_department IS NULL THEN
    RETURN false;
  END IF;
  SELECT * INTO d FROM core.departments WHERE tenant_id = v_tenant AND id = p_department;
  IF NOT FOUND THEN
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
             OR ( ra.scope_kind = 'BRANCHES' AND d.branch_id IS NOT NULL
                  AND EXISTS (SELECT 1 FROM core.role_assignment_branches rb
                               WHERE rb.tenant_id = ra.tenant_id AND rb.assignment_id = ra.id AND rb.branch_id = d.branch_id) )
             OR ( ra.scope_kind = 'DEPARTMENT'
                  AND EXISTS (SELECT 1 FROM core.role_assignment_departments rd
                               WHERE rd.tenant_id = ra.tenant_id AND rd.assignment_id = ra.id AND rd.department_id = d.id) ) )
  ) INTO v_ok;
  RETURN v_ok;
END $$;

-- core.holds_for_assignment of 0007 with one added case (DEPARTMENT). TENANT and BRANCHES behave exactly as before.
CREATE OR REPLACE FUNCTION core.holds_for_assignment(p_user uuid, p_permission text, p_assignment uuid)
RETURNS boolean
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
  v_branch uuid;
  v_department uuid;
  v_n integer := 0;
BEGIN
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = core.current_tenant_id() AND id = p_assignment;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  IF a.scope_kind = 'TENANT' THEN
    RETURN core.has_permission(p_user, p_permission, NULL);
  END IF;
  IF a.scope_kind = 'DEPARTMENT' THEN
    FOR v_department IN SELECT department_id FROM core.role_assignment_departments WHERE tenant_id = a.tenant_id AND assignment_id = a.id LOOP
      v_n := v_n + 1;
      IF NOT core.has_permission_in_department(p_user, p_permission, v_department) THEN
        RETURN false;
      END IF;
    END LOOP;
    RETURN v_n > 0;
  END IF;
  FOR v_branch IN SELECT branch_id FROM core.role_assignment_branches WHERE tenant_id = a.tenant_id AND assignment_id = a.id LOOP
    v_n := v_n + 1;
    IF NOT core.has_permission(p_user, p_permission, v_branch) THEN
      RETURN false;
    END IF;
  END LOOP;
  RETURN v_n > 0;
END $$;

-- DEPARTMENT-scope rules that the assignment guard of 0010 does not know: a sensitive role cannot take it, and it needs at least one
-- department before it can become ACTIVE. A separate trigger, so the guard of 0010 stays byte for byte as it was ("d" fires before "g").
CREATE FUNCTION core.role_assignments_department_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  r core.roles%ROWTYPE;
  v_n integer;
BEGIN
  IF NEW.scope_kind <> 'DEPARTMENT' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    SELECT * INTO r FROM core.roles WHERE tenant_id = NEW.tenant_id AND id = NEW.role_id;
    IF FOUND AND r.sensitive THEN
      RAISE EXCEPTION 'a sensitive role cannot be assigned with DEPARTMENT scope' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  ELSIF OLD.status = 'PENDING' AND NEW.status = 'ACTIVE' THEN
    SELECT count(*) INTO v_n FROM core.role_assignment_departments WHERE tenant_id = NEW.tenant_id AND assignment_id = NEW.id;
    IF v_n = 0 THEN
      RAISE EXCEPTION 'a DEPARTMENT assignment needs at least one department' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER role_assignments_department_guard BEFORE INSERT OR UPDATE ON core.role_assignments FOR EACH ROW EXECUTE FUNCTION core.role_assignments_department_guard();

-- ---------------------------------------------------------------- RLS and grants (same as role_assignment_branches)
ALTER TABLE core.role_assignment_departments ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.role_assignment_departments FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.role_assignment_departments FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id());
CREATE POLICY platform_admin_read ON core.role_assignment_departments FOR SELECT TO platform_admin USING (true);

REVOKE ALL ON core.role_assignment_departments FROM PUBLIC;
GRANT SELECT, INSERT ON core.role_assignment_departments TO app_runtime;
GRANT SELECT ON core.role_assignment_departments TO platform_admin;
REVOKE ALL ON FUNCTION core.has_permission_in_department(uuid, text, uuid), core.role_assignment_departments_guard(), core.role_assignments_department_guard() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.has_permission_in_department(uuid, text, uuid) TO app_runtime;

RESET ROLE;
