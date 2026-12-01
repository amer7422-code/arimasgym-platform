-- 0010_core_authorization_three_person.sql: amendment of dose 1C-2 (D03) after the owner's binding addendum of 2026-12-01 (03:54).
-- It changes ONE function (core.role_assignments_guard). No table changes; 0007 and 0008 stay as they were applied.
-- Rule (replaces the reading of 0008 where the proposer could also be the assignee): for a SENSITIVE role the three identities
--   proposer (assigned_by), approver (decided_by) and assignee (user_id) must be pairwise distinct.
--   1. proposer = approver  -> refused (23000), at approval.
--   2. approver = assignee  -> refused (23000), at approval.
--   3. proposer = assignee  -> refused (23000), at proposal (INSERT) AND again at approval (defence in depth, for a row that
--      reached PENDING by another path, for example inserted with triggers disabled during a bootstrap).
-- Everything else in the function is exactly as in 0008 (no escalation, scope checks, approval policy, revocation, last owner).
-- Not covered: non-sensitive roles keep the old rule (any holder of role.assign proposes and decides; no distinctness is required).
-- Not covered: the database cannot authenticate the actor; it compares the identities written in the row. The application layer must
--   put the authenticated user into assigned_by / decided_by (open follow-up F-5).
SET ROLE app_migrator;

CREATE OR REPLACE FUNCTION core.role_assignments_guard() RETURNS trigger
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
    IF r.sensitive AND NEW.assigned_by = NEW.user_id THEN
      RAISE EXCEPTION 'a sensitive assignment cannot be proposed by its own assignee (proposer, approver and assignee must be three different people)' USING ERRCODE = 'integrity_constraint_violation';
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
    IF NOT core.holds_role_permissions(NEW.assigned_by, NEW.role_id, NEW.id) THEN
      RAISE EXCEPTION 'the proposer does not hold every permission of this role over this scope (no escalation)' USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF r.sensitive THEN
      SELECT approver_permission INTO v_approver_perm FROM core.approval_policies
       WHERE tenant_id = NEW.tenant_id AND action_permission = 'role.assign_sensitive';
      IF NOT FOUND THEN
        RAISE EXCEPTION 'no approval policy for sensitive assignments in this tenant' USING ERRCODE = 'insufficient_privilege';
      END IF;
      -- owner addendum 2026-12-01 03:54: proposer, approver and assignee are pairwise distinct
      IF NEW.decided_by = NEW.assigned_by THEN
        RAISE EXCEPTION 'a sensitive assignment needs an approver other than the proposer' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      IF NEW.decided_by = NEW.user_id THEN
        RAISE EXCEPTION 'the assignee cannot approve their own sensitive assignment' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      IF NEW.assigned_by = NEW.user_id THEN
        RAISE EXCEPTION 'the proposer cannot be the assignee of a sensitive assignment' USING ERRCODE = 'integrity_constraint_violation';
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

RESET ROLE;
