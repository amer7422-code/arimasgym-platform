-- 0020_core_1c5_remediation.sql: Phase 1C dose 1C-5b, the remediation patch ordered by the owner after the independent acceptance review of 1C-5
-- (decision of 2026-12-02 06:05). Forward only; migrations 0001 to 0019 are untouched.
--
-- Finding 1 (High): a department (0019) or a branch (0007) could be added to a PENDING assignment while that assignment was being
-- activated. The guards of the two scope tables read the assignment without a lock, and the lock that the activation UPDATE holds on the
-- row (a "no key" update lock) does not conflict with the "key share" lock a foreign key check takes. So both transactions ran side by
-- side, the activation checked the authority of the approver over the set it could see, and the late addition committed unchecked.
-- Reproduced with two real sessions in the review: the approver (branch A1 only) activated an assignment that then covered a department
-- of branch A2.
--
-- LOCK PROTOCOL (every path that adds to a scope set, or leaves PENDING, follows this order; nothing takes them in another order):
--   1. the parent row core.role_assignments, FOR UPDATE            (the serialisation point of one assignment)
--   2. the scope rows it names, FOR SHARE, ordered by id            (core.departments or core.branches: they cannot be archived, moved or
--                                                                    closed between the authority check and the commit)
--   3. the role row core.roles, FOR SHARE                           (activation only: the role cannot be archived under the check)
-- Why it serialises: FOR UPDATE on the parent conflicts with every other FOR UPDATE and with the "no key" update lock of the activation,
-- so an insert and an activation of the SAME assignment can never be inside their critical sections together. Whoever comes second waits
-- for the commit and then re-reads: the insert finds the assignment no longer PENDING and is refused; the activation reads the committed
-- set, because every statement of a trigger function takes a fresh snapshot (the functions are VOLATILE, READ COMMITTED). Because the parent
-- lock is taken first and is exclusive per assignment, two paths on the same assignment cannot hold scope rows in opposite order; two paths
-- on different assignments take only FOR SHARE locks on the shared scope rows, which do not conflict with each other. Deadlock between
-- the scope paths is therefore not possible; a plain UPDATE of a department or branch row takes no further lock after its own.
-- No SECURITY DEFINER is added (S05 stays at six); app_runtime already holds the column privileges these locks need.
--
-- Finding 4 (Low): the audit rows of employee updates named only the status. The audit function gets old and new values of the few
-- audited columns of two tables (identifiers and statuses; no names, no free text).
SET ROLE app_migrator;

-- ---------------------------------------------------------------- 1. departments: lock the parent first, then the department
CREATE OR REPLACE FUNCTION core.role_assignment_departments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
  d core.departments%ROWTYPE;
BEGIN
  -- lock 1: the parent assignment. FOR UPDATE conflicts with the activation of the same assignment, so the two are serialised.
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'assignment not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF a.status <> 'PENDING' OR a.scope_kind <> 'DEPARTMENT' THEN
    RAISE EXCEPTION 'departments can be added only to a PENDING assignment with DEPARTMENT scope' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  -- lock 2: the department named by this row
  SELECT * INTO d FROM core.departments WHERE tenant_id = NEW.tenant_id AND id = NEW.department_id FOR SHARE;
  IF NOT FOUND OR d.status <> 'ACTIVE' THEN
    RAISE EXCEPTION 'only an ACTIVE department of this tenant can be named' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- 2. branches: the same protocol, replacing the guard of 0007
CREATE OR REPLACE FUNCTION core.role_assignment_branches_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  a core.role_assignments%ROWTYPE;
BEGIN
  -- lock 1: the parent assignment
  SELECT * INTO a FROM core.role_assignments WHERE tenant_id = NEW.tenant_id AND id = NEW.assignment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'assignment not found in this tenant' USING ERRCODE = 'foreign_key_violation';
  END IF;
  IF a.status <> 'PENDING' OR a.scope_kind <> 'BRANCHES' THEN
    RAISE EXCEPTION 'branches can be added only to a PENDING assignment with BRANCHES scope' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  -- lock 2: the branch named by this row. A branch that does not exist is left to the foreign key, as before.
  PERFORM 1 FROM core.branches b WHERE b.tenant_id = NEW.tenant_id AND b.id = NEW.branch_id FOR SHARE;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- 3. activation (and rejection): the same locks, BEFORE any authority check
-- Fires before role_assignments_department_guard ("d") and role_assignments_guard ("g") of 0019 and 0010, by trigger name order ("a").
-- The guard of 0010 then reads the scope set and judges the proposer and the approver on what is committed NOW, not on what was read
-- before the lock; nothing is cached across the lock.
CREATE FUNCTION core.role_assignments_scope_lock() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  -- lock 1: the parent assignment (explicit; not left to the implicit lock of the UPDATE itself)
  PERFORM 1 FROM core.role_assignments ra WHERE ra.tenant_id = NEW.tenant_id AND ra.id = NEW.id FOR UPDATE;
  -- lock 2: every scope row, in id order
  IF NEW.scope_kind = 'DEPARTMENT' THEN
    PERFORM 1 FROM core.departments d
     WHERE d.tenant_id = NEW.tenant_id
       AND d.id IN (SELECT rd.department_id FROM core.role_assignment_departments rd WHERE rd.tenant_id = NEW.tenant_id AND rd.assignment_id = NEW.id)
     ORDER BY d.id FOR SHARE;
  ELSIF NEW.scope_kind = 'BRANCHES' THEN
    PERFORM 1 FROM core.branches b
     WHERE b.tenant_id = NEW.tenant_id
       AND b.id IN (SELECT rb.branch_id FROM core.role_assignment_branches rb WHERE rb.tenant_id = NEW.tenant_id AND rb.assignment_id = NEW.id)
     ORDER BY b.id FOR SHARE;
  END IF;
  -- lock 3: the role
  PERFORM 1 FROM core.roles r WHERE r.tenant_id = NEW.tenant_id AND r.id = NEW.role_id FOR SHARE;
  RETURN NEW;
END $$;
CREATE TRIGGER role_assignments_a_scope_lock BEFORE UPDATE ON core.role_assignments FOR EACH ROW
  WHEN (OLD.status = 'PENDING' AND NEW.status <> 'PENDING')
  EXECUTE FUNCTION core.role_assignments_scope_lock();
REVOKE ALL ON FUNCTION core.role_assignments_scope_lock() FROM PUBLIC;

-- ---------------------------------------------------------------- 4. audit: old and new values for employees and their branch assignments
-- Same function, same owner, SECURITY DEFINER and fixed search_path as in 0017 and 0018 (S05, S05b). Only the details of the rows written
-- for core.employees and core.employee_branch_assignments grow; every other caller (the person operations, departments, positions)
-- writes exactly what it wrote before. Event names are unchanged.
--   old_value / new_value: JSON objects holding only the audited columns that changed (identifiers, status, end date). On an INSERT
--   old_value is JSON null and new_value holds every audited column. A column that becomes or stops being NULL appears with JSON null.
--   Not exposed: termination reason, names, dates of birth or anything else typed by a person.
CREATE OR REPLACE FUNCTION core.person_operation_audit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid;
  v_jti uuid;
  v_action text;
  v_keys text[];
  v_old jsonb;
  v_new jsonb;
  v_details jsonb;
BEGIN
  SELECT va.o_actor, va.o_jti INTO v_actor, v_jti FROM core.verified_actor() va;
  v_action := 'security.' || TG_ARGV[0] || '.' ||
              CASE WHEN TG_OP = 'INSERT' THEN coalesce(TG_ARGV[1], 'proposed') WHEN NEW.status IS DISTINCT FROM OLD.status THEN lower(NEW.status) ELSE 'updated' END;
  v_details := jsonb_build_object('sql_operation', TG_OP,
                                  'from_status', CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
                                  'to_status', NEW.status,
                                  'assertion_jti', v_jti);
  v_keys := CASE TG_ARGV[0]
              WHEN 'employee' THEN ARRAY['status', 'primary_branch_id', 'department_id', 'position_id']
              WHEN 'employee_branch_assignment' THEN ARRAY['status', 'ended_on']
            END;
  IF v_keys IS NOT NULL THEN
    IF TG_OP = 'INSERT' THEN
      v_old := 'null'::jsonb;
      SELECT coalesce(jsonb_object_agg(k, to_jsonb(NEW) -> k), '{}'::jsonb) INTO v_new FROM unnest(v_keys) AS k;
    ELSE
      SELECT coalesce(jsonb_object_agg(k, to_jsonb(OLD) -> k), '{}'::jsonb), coalesce(jsonb_object_agg(k, to_jsonb(NEW) -> k), '{}'::jsonb)
        INTO v_old, v_new
        FROM unnest(v_keys) AS k
       WHERE (to_jsonb(OLD) -> k) IS DISTINCT FROM (to_jsonb(NEW) -> k);
    END IF;
    v_details := v_details || jsonb_build_object('old_value', v_old, 'new_value', v_new);
  END IF;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (NEW.tenant_id, CASE WHEN v_actor IS NULL THEN 'SYSTEM' ELSE 'USER' END, v_actor, v_action, TG_ARGV[0], NEW.id, v_details);
  RETURN NULL;
END $$;

-- ---------------------------------------------------------------- 5. merge steps against a concurrent hire (found by test EK-3 of 55_scope_lock_concurrency.sh)
-- 0018 made the hire guard take FOR SHARE on the persons row and then look for an open merge operation, but the merge-side guards read
-- core.employees without locking anything, so a proposal and a hire of the same Person could both commit (neither saw the other's uncommitted
-- row). The merge-side guards now take FOR NO KEY UPDATE on the Person row(s) BEFORE looking for blockers. FOR NO KEY UPDATE conflicts with the
-- hire's FOR SHARE, so one side waits for the other's commit and then (fresh READ COMMITTED statement snapshot) sees it:
--   hire first   -> the proposal / approval / execution finds the employee record and is refused (the D-4 block, unchanged);
--   proposal first -> the hire finds the open operation and is refused (the 0018 rule, unchanged).
-- Order: persons rows by id, as for the scope locks. The blocking policy itself is not touched; any employee record (live or terminated) blocks.
CREATE OR REPLACE FUNCTION core.person_merge_block_guard() RETURNS trigger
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
  PERFORM 1 FROM core.persons p WHERE p.tenant_id = v_tenant AND p.id IN (v_src, v_dst) ORDER BY p.id FOR NO KEY UPDATE;
  v_b := core.person_merge_blockers(v_tenant, v_src) || core.person_merge_blockers(v_tenant, v_dst);
  IF array_length(v_b, 1) > 0 THEN
    RAISE EXCEPTION 'person merge and unmerge are refused: an employee record exists (blocking relationships: %)', array_to_string(v_b, ', ')
      USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- the row being reactivated (OLD.id) is already locked by the UPDATE itself; the other Person of the pair is locked here before the check
CREATE OR REPLACE FUNCTION core.persons_reactivation_block_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_b text[];
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this person step' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM 1 FROM core.persons p WHERE p.tenant_id = v_tenant AND p.id = OLD.merged_into FOR NO KEY UPDATE;
  v_b := core.person_merge_blockers(v_tenant, OLD.id) || core.person_merge_blockers(v_tenant, OLD.merged_into);
  IF array_length(v_b, 1) > 0 THEN
    RAISE EXCEPTION 'person unmerge is refused: an employee record exists (blocking relationships: %)', array_to_string(v_b, ', ')
      USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

RESET ROLE;
