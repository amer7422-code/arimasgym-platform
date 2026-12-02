-- 0018_core_employee_core.sql: Phase 1C dose 1C-5 (D18 Employee core, CC-02), owner authorisation of 2026-12-02 02:15.
-- Built here (forward only; 0001 to 0017 are untouched):
--   core.departments                   departments of a tenant, optionally tied to one branch, optional parent department
--   core.positions                     job titles (no pay data)
--   core.employees                     one employee record per employment of a Person; database-assigned employee number; soft termination
--   core.employee_branch_assignments   which branches an employee works in, with dates
--   D-4 policy                         an employee record BLOCKS person merge and unmerge: new registry classification MERGE_BLOCKING,
--                                      core.person_merge_blockers(), and guards on the merge and unmerge steps
--   F-5 audit                          every change of the four tables writes a security.* audit row naming the VERIFIED actor
-- Decisions (owner, 2026-12-02): D-2 the User to Person link stays out; D-3 NO contract, salary, shift, leave or payroll table here;
-- D-4 merge and unmerge are refused while an employee record exists, until a dedicated domain handler is built and authorised.
-- Limits (not hidden):
--   * No permission code exists for employee work yet (the 11-code catalogue of 1C-2 is unchanged). Like the Person tables, the database
--     isolates the tenant and enforces the invariants below; the application must authorise the caller first (Phase 2).
--   * The employee is a Person of the tenant; there is no link from a staff user to an employee (D-2), so "this user is that employee"
--     is not known to the database.
--   * The audit row names the verified actor when one was established in the transaction (F-5); otherwise it names SYSTEM.
--   * A department is not moved or re-parented after creation (code, branch and parent are fixed): archive it and create another.
--   * A TERMINATED employee is final. A rehire is a NEW employee record for the same Person (history is kept, number is new).
-- The platform operator has no access to any of these tables (personal and organisational data of a tenant).
SET ROLE app_migrator;

-- ---------------------------------------------------------------- departments
CREATE TABLE core.departments (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  branch_id   uuid,
  parent_id   uuid,
  code        text NOT NULL,
  name_ar     text,
  name_en     text,
  status      text NOT NULL DEFAULT 'ACTIVE',
  archived_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, code),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id),
  FOREIGN KEY (tenant_id, parent_id) REFERENCES core.departments (tenant_id, id),
  CONSTRAINT departments_code_check CHECK (code ~ '^[A-Z0-9_-]{1,32}$'),
  CONSTRAINT departments_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT departments_status_check CHECK (status IN ('ACTIVE','ARCHIVED')),
  CONSTRAINT departments_archived_check CHECK ((status = 'ARCHIVED') = (archived_at IS NOT NULL)),
  CONSTRAINT departments_parent_check CHECK (parent_id IS DISTINCT FROM id)
);
CREATE INDEX departments_branch_idx ON core.departments (tenant_id, branch_id);
CREATE INDEX departments_parent_idx ON core.departments (tenant_id, parent_id);

-- ---------------------------------------------------------------- positions
CREATE TABLE core.positions (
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
  CONSTRAINT positions_code_check CHECK (code ~ '^[A-Z0-9_-]{1,32}$'),
  CONSTRAINT positions_name_check CHECK ((name_ar IS NOT NULL AND length(btrim(name_ar)) > 0) OR (name_en IS NOT NULL AND length(btrim(name_en)) > 0)),
  CONSTRAINT positions_status_check CHECK (status IN ('ACTIVE','ARCHIVED')),
  CONSTRAINT positions_archived_check CHECK ((status = 'ARCHIVED') = (archived_at IS NOT NULL))
);

-- ---------------------------------------------------------------- employees
CREATE TABLE core.employees (
  id                 uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id          uuid NOT NULL REFERENCES core.tenants(id),
  person_id          uuid NOT NULL,
  employee_no        bigint NOT NULL DEFAULT 0,
  status             text NOT NULL DEFAULT 'ACTIVE',
  hire_date          date NOT NULL,
  terminated_on      date,
  termination_reason text,
  primary_branch_id  uuid NOT NULL,
  department_id      uuid,
  position_id        uuid,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, employee_no),
  FOREIGN KEY (tenant_id, person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, primary_branch_id) REFERENCES core.branches (tenant_id, id),
  FOREIGN KEY (tenant_id, department_id) REFERENCES core.departments (tenant_id, id),
  FOREIGN KEY (tenant_id, position_id) REFERENCES core.positions (tenant_id, id),
  CONSTRAINT employees_status_check CHECK (status IN ('ACTIVE','ON_LEAVE','TERMINATED')),
  CONSTRAINT employees_no_check CHECK (employee_no > 0),
  CONSTRAINT employees_hire_date_check CHECK (hire_date BETWEEN DATE '1950-01-01' AND DATE '2100-01-01'),
  CONSTRAINT employees_terminated_check CHECK ((status = 'TERMINATED') = (terminated_on IS NOT NULL)),
  CONSTRAINT employees_terminated_after_hire_check CHECK (terminated_on IS NULL OR terminated_on >= hire_date),
  CONSTRAINT employees_reason_check CHECK ((status = 'TERMINATED') = (termination_reason IS NOT NULL)
                                           AND (termination_reason IS NULL OR length(btrim(termination_reason)) BETWEEN 3 AND 500))
);
-- one live (ACTIVE or ON_LEAVE) employee record per person and tenant; terminated records stay as history
CREATE UNIQUE INDEX employees_one_live_per_person_uq ON core.employees (tenant_id, person_id) WHERE status IN ('ACTIVE','ON_LEAVE');
CREATE INDEX employees_person_idx ON core.employees (tenant_id, person_id);
CREATE INDEX employees_branch_idx ON core.employees (tenant_id, primary_branch_id);
CREATE INDEX employees_department_idx ON core.employees (tenant_id, department_id) WHERE department_id IS NOT NULL;
CREATE INDEX employees_position_idx ON core.employees (tenant_id, position_id) WHERE position_id IS NOT NULL;

-- ---------------------------------------------------------------- employee_branch_assignments
CREATE TABLE core.employee_branch_assignments (
  id          uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id   uuid NOT NULL REFERENCES core.tenants(id),
  employee_id uuid NOT NULL,
  branch_id   uuid NOT NULL,
  status      text NOT NULL DEFAULT 'ACTIVE',
  started_on  date NOT NULL,
  ended_on    date,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, employee_id) REFERENCES core.employees (tenant_id, id),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES core.branches (tenant_id, id),
  CONSTRAINT eba_status_check CHECK (status IN ('ACTIVE','ENDED')),
  CONSTRAINT eba_ended_check CHECK ((status = 'ENDED') = (ended_on IS NOT NULL)),
  CONSTRAINT eba_dates_check CHECK (ended_on IS NULL OR ended_on >= started_on)
);
CREATE UNIQUE INDEX eba_one_live_per_branch_uq ON core.employee_branch_assignments (tenant_id, employee_id, branch_id) WHERE status = 'ACTIVE';
CREATE INDEX eba_branch_idx ON core.employee_branch_assignments (tenant_id, branch_id, status);

-- ---------------------------------------------------------------- guards
-- Every guard needs the tenant context of the row (the application sets it; RLS depends on it too).
CREATE FUNCTION core.departments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  b core.branches%ROWTYPE;
  p core.departments%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this department' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a department is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.branch_id IS NOT NULL THEN
      SELECT * INTO b FROM core.branches WHERE tenant_id = NEW.tenant_id AND id = NEW.branch_id;
      IF NOT FOUND OR b.status <> 'ACTIVE' OR b.deleted_at IS NOT NULL THEN
        RAISE EXCEPTION 'the branch of a department must be an ACTIVE branch of this tenant' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    IF NEW.parent_id IS NOT NULL THEN
      SELECT * INTO p FROM core.departments WHERE tenant_id = NEW.tenant_id AND id = NEW.parent_id;
      IF NOT FOUND OR p.status <> 'ACTIVE' THEN
        RAISE EXCEPTION 'the parent department must be an ACTIVE department of this tenant' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      -- a child may not widen its parent: under a branch department the child is in the same branch
      IF p.branch_id IS NOT NULL AND NEW.branch_id IS DISTINCT FROM p.branch_id THEN
        RAISE EXCEPTION 'a department under a branch department belongs to the same branch' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    RETURN NEW;
  END IF;
  -- UPDATE: code, branch and parent are fixed (so no cycle can ever form: a parent always exists before its children)
  IF NEW.code <> OLD.code OR NEW.branch_id IS DISTINCT FROM OLD.branch_id OR NEW.parent_id IS DISTINCT FROM OLD.parent_id THEN
    RAISE EXCEPTION 'code, branch and parent of a department cannot change; archive it and create another' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ARCHIVED' AND (NEW.status <> 'ARCHIVED' OR NEW.archived_at IS DISTINCT FROM OLD.archived_at
                                  OR NEW.name_ar IS DISTINCT FROM OLD.name_ar OR NEW.name_en IS DISTINCT FROM OLD.name_en) THEN
    RAISE EXCEPTION 'an archived department is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ACTIVE' AND NEW.status = 'ARCHIVED' THEN
    NEW.archived_at := coalesce(NEW.archived_at, now());
    IF EXISTS (SELECT 1 FROM core.employees e WHERE e.tenant_id = NEW.tenant_id AND e.department_id = NEW.id AND e.status <> 'TERMINATED') THEN
      RAISE EXCEPTION 'a department with live employees cannot be archived' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM core.departments c WHERE c.tenant_id = NEW.tenant_id AND c.parent_id = NEW.id AND c.status = 'ACTIVE') THEN
      RAISE EXCEPTION 'a department with ACTIVE child departments cannot be archived' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.positions_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE v_tenant uuid := core.current_tenant_id();
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this position' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a position is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.code <> OLD.code THEN
    RAISE EXCEPTION 'the code of a position cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ARCHIVED' AND (NEW.status <> 'ARCHIVED' OR NEW.archived_at IS DISTINCT FROM OLD.archived_at
                                  OR NEW.name_ar IS DISTINCT FROM OLD.name_ar OR NEW.name_en IS DISTINCT FROM OLD.name_en) THEN
    RAISE EXCEPTION 'an archived position is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ACTIVE' AND NEW.status = 'ARCHIVED' THEN
    NEW.archived_at := coalesce(NEW.archived_at, now());
    IF EXISTS (SELECT 1 FROM core.employees e WHERE e.tenant_id = NEW.tenant_id AND e.position_id = NEW.id AND e.status <> 'TERMINATED') THEN
      RAISE EXCEPTION 'a position held by live employees cannot be archived' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- The department of an employee is a department of the tenant that is not tied to another branch than the employee's primary branch.
CREATE FUNCTION core.employee_check_refs(p_tenant uuid, p_branch uuid, p_department uuid, p_position uuid) RETURNS void
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  b core.branches%ROWTYPE;
  d core.departments%ROWTYPE;
  p core.positions%ROWTYPE;
BEGIN
  SELECT * INTO b FROM core.branches WHERE tenant_id = p_tenant AND id = p_branch;
  IF NOT FOUND OR b.status <> 'ACTIVE' OR b.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'the primary branch must be an ACTIVE branch of this tenant' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF p_department IS NOT NULL THEN
    SELECT * INTO d FROM core.departments WHERE tenant_id = p_tenant AND id = p_department;
    IF NOT FOUND OR d.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'the department must be an ACTIVE department of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF d.branch_id IS NOT NULL AND d.branch_id <> p_branch THEN
      RAISE EXCEPTION 'the department belongs to another branch than the primary branch of the employee' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  IF p_position IS NOT NULL THEN
    SELECT * INTO p FROM core.positions WHERE tenant_id = p_tenant AND id = p_position;
    IF NOT FOUND OR p.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'the position must be an ACTIVE position of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
END $$;

CREATE FUNCTION core.employees_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_today date;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this employee' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'an employee record is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.employee_no IS DISTINCT FROM 0 THEN
      RAISE EXCEPTION 'the employee number is assigned by the database; leave it out' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    -- the Person must be a live (ACTIVE, not merged) person of this tenant and must not be inside an open merge or unmerge operation
    PERFORM 1 FROM core.persons p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.person_id AND p.status = 'ACTIVE' FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'an employee record needs an ACTIVE person of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM core.person_merge_operations o
                WHERE o.tenant_id = NEW.tenant_id AND o.status IN ('PROPOSED','APPROVED') AND NEW.person_id IN (o.source_person_id, o.target_person_id)) THEN
      RAISE EXCEPTION 'the person is inside an open merge operation; settle it before creating an employee record' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    PERFORM core.employee_check_refs(NEW.tenant_id, NEW.primary_branch_id, NEW.department_id, NEW.position_id);
    NEW.employee_no := core.next_sequence('employee');
    RETURN NEW;
  END IF;

  -- UPDATE
  IF NEW.person_id <> OLD.person_id OR NEW.employee_no <> OLD.employee_no OR NEW.hire_date <> OLD.hire_date THEN
    RAISE EXCEPTION 'the person, the employee number and the hire date of an employee record never change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'TERMINATED' THEN
    RAISE EXCEPTION 'a terminated employee record is final; a rehire is a new record' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status <> NEW.status AND NOT ((OLD.status = 'ACTIVE' AND NEW.status IN ('ON_LEAVE','TERMINATED'))
                                       OR (OLD.status = 'ON_LEAVE' AND NEW.status IN ('ACTIVE','TERMINATED'))) THEN
    RAISE EXCEPTION 'transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'TERMINATED' THEN
    SELECT (now() AT TIME ZONE b.timezone)::date INTO v_today FROM core.branches b WHERE b.tenant_id = NEW.tenant_id AND b.id = NEW.primary_branch_id;
    IF NEW.terminated_on > v_today THEN
      RAISE EXCEPTION 'the termination date cannot be in the future (branch local date %)', v_today USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  ELSE
    IF NEW.primary_branch_id <> OLD.primary_branch_id THEN
      -- the new primary branch must already be a live assignment of this employee
      IF NOT EXISTS (SELECT 1 FROM core.employee_branch_assignments a
                      WHERE a.tenant_id = NEW.tenant_id AND a.employee_id = NEW.id AND a.branch_id = NEW.primary_branch_id AND a.status = 'ACTIVE') THEN
        RAISE EXCEPTION 'the new primary branch needs an ACTIVE branch assignment of this employee first' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
    END IF;
    IF NEW.primary_branch_id <> OLD.primary_branch_id OR NEW.department_id IS DISTINCT FROM OLD.department_id
       OR NEW.position_id IS DISTINCT FROM OLD.position_id THEN
      PERFORM core.employee_check_refs(NEW.tenant_id, NEW.primary_branch_id,
                                       CASE WHEN NEW.department_id IS DISTINCT FROM OLD.department_id OR NEW.primary_branch_id <> OLD.primary_branch_id THEN NEW.department_id END,
                                       CASE WHEN NEW.position_id IS DISTINCT FROM OLD.position_id THEN NEW.position_id END);
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- a new employee works in the primary branch from the hire date
CREATE FUNCTION core.employees_after_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO core.employee_branch_assignments (tenant_id, employee_id, branch_id, status, started_on)
    VALUES (NEW.tenant_id, NEW.id, NEW.primary_branch_id, 'ACTIVE', NEW.hire_date);
  RETURN NULL;
END $$;

-- terminating an employee ends every live branch assignment at the termination date (never before it started)
CREATE FUNCTION core.employees_after_terminate() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE core.employee_branch_assignments
     SET status = 'ENDED', ended_on = greatest(started_on, NEW.terminated_on)
   WHERE tenant_id = NEW.tenant_id AND employee_id = NEW.id AND status = 'ACTIVE';
  RETURN NULL;
END $$;

CREATE FUNCTION core.employee_branch_assignments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  e core.employees%ROWTYPE;
  b core.branches%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this branch assignment' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO e FROM core.employees WHERE tenant_id = NEW.tenant_id AND id = NEW.employee_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'employee not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a branch assignment is created ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF e.status = 'TERMINATED' THEN
      RAISE EXCEPTION 'a terminated employee takes no new branch assignment' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT * INTO b FROM core.branches WHERE tenant_id = NEW.tenant_id AND id = NEW.branch_id;
    IF NOT FOUND OR b.status <> 'ACTIVE' OR b.deleted_at IS NOT NULL THEN
      RAISE EXCEPTION 'the branch must be an ACTIVE branch of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.started_on < e.hire_date THEN
      RAISE EXCEPTION 'a branch assignment cannot start before the hire date' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.employee_id <> OLD.employee_id OR NEW.branch_id <> OLD.branch_id OR NEW.started_on <> OLD.started_on THEN
    RAISE EXCEPTION 'who, where and since when of a branch assignment cannot change' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF OLD.status = 'ENDED' THEN
    RAISE EXCEPTION 'an ended branch assignment is final' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.status = 'ENDED' AND e.status <> 'TERMINATED' AND e.primary_branch_id = NEW.branch_id THEN
    RAISE EXCEPTION 'the primary branch assignment cannot be ended while the employee is not terminated' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- triggers
CREATE TRIGGER departments_guard BEFORE INSERT OR UPDATE ON core.departments FOR EACH ROW EXECUTE FUNCTION core.departments_guard();
CREATE TRIGGER positions_guard BEFORE INSERT OR UPDATE ON core.positions FOR EACH ROW EXECUTE FUNCTION core.positions_guard();
CREATE TRIGGER employees_guard BEFORE INSERT OR UPDATE ON core.employees FOR EACH ROW EXECUTE FUNCTION core.employees_guard();
CREATE TRIGGER employee_branch_assignments_guard BEFORE INSERT OR UPDATE ON core.employee_branch_assignments FOR EACH ROW EXECUTE FUNCTION core.employee_branch_assignments_guard();
CREATE TRIGGER employees_after_insert AFTER INSERT ON core.employees FOR EACH ROW EXECUTE FUNCTION core.employees_after_insert();
CREATE TRIGGER employees_after_terminate AFTER UPDATE OF status ON core.employees FOR EACH ROW
  WHEN (NEW.status = 'TERMINATED' AND OLD.status <> 'TERMINATED') EXECUTE FUNCTION core.employees_after_terminate();
CREATE TRIGGER departments_touch BEFORE UPDATE ON core.departments FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER positions_touch BEFORE UPDATE ON core.positions FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER employees_touch BEFORE UPDATE ON core.employees FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER employee_branch_assignments_touch BEFORE UPDATE ON core.employee_branch_assignments FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();
CREATE TRIGGER departments_tenant_immutable BEFORE UPDATE ON core.departments FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER positions_tenant_immutable BEFORE UPDATE ON core.positions FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER employees_tenant_immutable BEFORE UPDATE ON core.employees FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER employee_branch_assignments_tenant_immutable BEFORE UPDATE ON core.employee_branch_assignments FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
-- no physical delete (the runtime has no DELETE grant; this also stops any other role that gets one)
CREATE TRIGGER departments_no_delete BEFORE DELETE ON core.departments FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER positions_no_delete BEFORE DELETE ON core.positions FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER employees_no_delete BEFORE DELETE ON core.employees FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER employee_branch_assignments_no_delete BEFORE DELETE ON core.employee_branch_assignments FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();

-- ---------------------------------------------------------------- F-5 audit enforcement
-- The audit function of 0017 labels an INSERT "proposed", which is right for an operation row and wrong for a record. It gets an optional
-- second argument for the insert verb; every existing caller passes one argument and keeps the old label. Owner, SECURITY DEFINER and the
-- fixed search_path are unchanged (S05, S05b).
CREATE OR REPLACE FUNCTION core.person_operation_audit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid;
  v_jti uuid;
  v_action text;
BEGIN
  SELECT va.o_actor, va.o_jti INTO v_actor, v_jti FROM core.verified_actor() va;
  v_action := 'security.' || TG_ARGV[0] || '.' ||
              CASE WHEN TG_OP = 'INSERT' THEN coalesce(TG_ARGV[1], 'proposed') WHEN NEW.status IS DISTINCT FROM OLD.status THEN lower(NEW.status) ELSE 'updated' END;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, TG_ARGV[0], NEW.id,
            jsonb_build_object('sql_operation', TG_OP,
                               'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                               'to_status', NEW.status,
                               'assertion_jti', v_jti));
  RETURN NULL;
END $$;

CREATE TRIGGER departments_audit AFTER INSERT OR UPDATE ON core.departments FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('department', 'created');
CREATE TRIGGER positions_audit AFTER INSERT OR UPDATE ON core.positions FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('position', 'created');
CREATE TRIGGER employees_audit AFTER INSERT OR UPDATE ON core.employees FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('employee', 'created');
CREATE TRIGGER employee_branch_assignments_audit AFTER INSERT OR UPDATE ON core.employee_branch_assignments FOR EACH ROW EXECUTE FUNCTION core.person_operation_audit('employee_branch_assignment', 'created');

-- ---------------------------------------------------------------- D-4: an employee record blocks person merge and unmerge
-- New classification MERGE_BLOCKING: a person who appears in such a relationship can be neither merged nor unmerged (as source or target)
-- until a dedicated domain handler is built and authorised. The vocabulary of 0012 is widened by a forward migration.
ALTER TABLE core.person_relationship_registry DROP CONSTRAINT person_registry_classification_check;
ALTER TABLE core.person_relationship_registry ADD CONSTRAINT person_registry_classification_check
  CHECK (classification IN ('REPOINTABLE','IMMUTABLE_HISTORICAL','FINANCIAL_SPECIAL','CLINICAL_SENSITIVE','MERGE_BLOCKING'));
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES
  ('core', 'employees', 'person_id', 'MERGE_BLOCKING',
   'Any employee record (live or terminated) blocks merge and unmerge of its person until a dedicated employee merge handler is built and authorised.');

-- The relationships of a person that block a merge or unmerge, as "schema.table" names (empty array when none). SECURITY INVOKER: RLS applies
-- and the tenant is passed explicitly, so a caller without the tenant context sees nothing and the guards below refuse that case anyway.
CREATE FUNCTION core.person_merge_blockers(p_tenant uuid, p_person uuid) RETURNS text[]
LANGUAGE plpgsql STABLE AS $$
#variable_conflict use_column
DECLARE
  r core.person_relationship_registry%ROWTYPE;
  v_hit boolean;
  v_out text[] := ARRAY[]::text[];
BEGIN
  FOR r IN SELECT * FROM core.person_relationship_registry WHERE classification = 'MERGE_BLOCKING' ORDER BY ref_schema, ref_table, ref_column LOOP
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM %I.%I WHERE tenant_id = $1 AND %I = $2)', r.ref_schema, r.ref_table, r.ref_column)
      INTO v_hit USING p_tenant, p_person;
    IF v_hit THEN
      v_out := v_out || (r.ref_schema || '.' || r.ref_table);
    END IF;
  END LOOP;
  RETURN v_out;
END $$;

CREATE FUNCTION core.person_merge_block_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_src uuid;
  v_dst uuid;
  v_b text[];
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this person step' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_TABLE_NAME = 'person_merges' THEN
    v_src := NEW.merged_id; v_dst := NEW.survivor_id;
  ELSE
    v_src := NEW.source_person_id; v_dst := NEW.target_person_id;
  END IF;
  v_b := core.person_merge_blockers(v_tenant, v_src) || core.person_merge_blockers(v_tenant, v_dst);
  IF array_length(v_b, 1) > 0 THEN
    RAISE EXCEPTION 'person merge and unmerge are refused: an employee record exists (blocking relationships: %)', array_to_string(v_b, ', ')
      USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- every step that proposes, approves or executes a merge or an unmerge re-checks, so a record created after the proposal still blocks
CREATE TRIGGER person_merge_operations_block_guard BEFORE INSERT OR UPDATE OF status ON core.person_merge_operations
  FOR EACH ROW WHEN (NEW.status IN ('PROPOSED','APPROVED','EXECUTED')) EXECUTE FUNCTION core.person_merge_block_guard();
CREATE TRIGGER person_unmerge_operations_block_guard BEFORE INSERT OR UPDATE OF status ON core.person_unmerge_operations
  FOR EACH ROW WHEN (NEW.status IN ('PROPOSED','APPROVED','EXECUTED')) EXECUTE FUNCTION core.person_merge_block_guard();
CREATE TRIGGER person_merges_block_guard BEFORE INSERT ON core.person_merges FOR EACH ROW EXECUTE FUNCTION core.person_merge_block_guard();

-- the last door of an unmerge: reactivating a MERGED person (the older single-step path included)
CREATE FUNCTION core.persons_reactivation_block_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_b text[];
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this person step' USING ERRCODE = 'insufficient_privilege';
  END IF;
  v_b := core.person_merge_blockers(v_tenant, OLD.id) || core.person_merge_blockers(v_tenant, OLD.merged_into);
  IF array_length(v_b, 1) > 0 THEN
    RAISE EXCEPTION 'person unmerge is refused: an employee record exists (blocking relationships: %)', array_to_string(v_b, ', ')
      USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER persons_reactivation_block_guard BEFORE UPDATE OF status ON core.persons
  FOR EACH ROW WHEN (OLD.status = 'MERGED' AND NEW.status = 'ACTIVE') EXECUTE FUNCTION core.persons_reactivation_block_guard();

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['departments','positions','employees','employee_branch_assignments'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.departments, core.positions, core.employees, core.employee_branch_assignments FROM PUBLIC;
GRANT SELECT, INSERT ON core.departments, core.positions, core.employees, core.employee_branch_assignments TO app_runtime;
GRANT UPDATE (name_ar, name_en, status, archived_at) ON core.departments, core.positions TO app_runtime;
GRANT UPDATE (status, terminated_on, termination_reason, primary_branch_id, department_id, position_id) ON core.employees TO app_runtime;
GRANT UPDATE (status, ended_on) ON core.employee_branch_assignments TO app_runtime;
REVOKE ALL ON FUNCTION core.departments_guard(), core.positions_guard(), core.employee_check_refs(uuid, uuid, uuid, uuid), core.employees_guard(),
  core.employees_after_insert(), core.employees_after_terminate(), core.employee_branch_assignments_guard(), core.person_merge_blockers(uuid, uuid),
  core.person_merge_block_guard(), core.persons_reactivation_block_guard() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.person_merge_blockers(uuid, uuid), core.employee_check_refs(uuid, uuid, uuid, uuid) TO app_runtime;

RESET ROLE;
