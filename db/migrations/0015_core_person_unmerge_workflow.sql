-- 0015_core_person_unmerge_workflow.sql: Phase 1C dose 1C-4, review remediation (owner authorisation "PHASE 1C-4 REVIEW REMEDIATION ONLY", item 1).
-- Unmerge follows the same strict three-person rule as merge. Before this migration a single holder of person.merge could reverse a merge
-- (core.person_unmerge(uuid, text) needed only that permission) and could even UPDATE the merge operation to REVERSED directly.
--   * a separate operation, core.person_unmerge_operations: PROPOSED -> APPROVED -> EXECUTED (or REJECTED / INVALIDATED), driven by 0016;
--   * proposer, approver and executor are pairwise different (three named CHECK constraints plus the guard trigger); the dedicated
--     permission person.merge over the whole tenant is required for every step; nothing new is granted automatically (no seed change),
--     and the tenant permission ceiling still applies (core.has_permission);
--   * the approval is bound to a fingerprint of the exact operation: merge operation, source, target, reason, both persons (including
--     updated_at) and the set of ledger rows to restore. A material change after approval makes the execution return INVALIDATED;
--   * the merge operation can be set to REVERSED only while an APPROVED unmerge operation for exactly that merge exists, its fingerprint
--     still matches, and the session actor is the executor: a direct UPDATE no longer bypasses the three people;
--   * a deferred check refuses to commit a REVERSED merge whose rows were not restored or whose person is not ACTIVE again.
-- Database limit that remains (follow-up F-5): core.set_actor() is not authenticated; see docs/phase-1c/ACTOR-TRUST-BOUNDARY.md.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- person_unmerge_operations
CREATE TABLE core.person_unmerge_operations (
  id                   uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id            uuid NOT NULL REFERENCES core.tenants(id),
  merge_operation_id   uuid NOT NULL,
  source_person_id     uuid NOT NULL,
  target_person_id     uuid NOT NULL,
  reason               text NOT NULL,
  idempotency_key      text NOT NULL,
  status               text NOT NULL DEFAULT 'PROPOSED',
  proposed_by          uuid NOT NULL,
  proposed_at          timestamptz NOT NULL DEFAULT now(),
  approved_by          uuid,
  approved_at          timestamptz,
  approval_fingerprint text,
  executed_by          uuid,
  executed_at          timestamptz,
  rejected_by          uuid,
  rejected_at          timestamptz,
  rejection_reason     text,
  invalidated_reason   text,
  created_at           timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, idempotency_key),
  FOREIGN KEY (tenant_id, merge_operation_id) REFERENCES core.person_merge_operations (tenant_id, id),
  FOREIGN KEY (tenant_id, source_person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, target_person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, proposed_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, approved_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, executed_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, rejected_by) REFERENCES core.users (tenant_id, id),
  CONSTRAINT person_unmerge_ops_status_check CHECK (status IN ('PROPOSED','APPROVED','EXECUTED','REJECTED','INVALIDATED')),
  CONSTRAINT person_unmerge_ops_distinct_check CHECK (source_person_id <> target_person_id),
  CONSTRAINT person_unmerge_ops_reason_check CHECK (length(btrim(reason)) BETWEEN 3 AND 1000),
  CONSTRAINT person_unmerge_ops_key_check CHECK (length(idempotency_key) BETWEEN 8 AND 120),
  -- separation of duties: the three people are pairwise different (each equality has its own named constraint)
  CONSTRAINT person_unmerge_ops_sod_proposer_approver_check CHECK (approved_by IS NULL OR approved_by <> proposed_by),
  CONSTRAINT person_unmerge_ops_sod_approver_executor_check CHECK (approved_by IS NULL OR executed_by IS NULL OR executed_by <> approved_by),
  CONSTRAINT person_unmerge_ops_sod_proposer_executor_check CHECK (executed_by IS NULL OR executed_by <> proposed_by),
  -- whoever rejects an approved operation at execution is a third person too
  CONSTRAINT person_unmerge_ops_sod_rejector_check CHECK (rejected_by IS NULL OR (rejected_by <> proposed_by AND rejected_by IS DISTINCT FROM approved_by)),
  CONSTRAINT person_unmerge_ops_state_check CHECK (
       (status = 'PROPOSED'    AND approved_by IS NULL AND executed_by IS NULL AND rejected_by IS NULL)
    OR (status = 'APPROVED'    AND approved_by IS NOT NULL AND approval_fingerprint IS NOT NULL AND executed_by IS NULL AND rejected_by IS NULL)
    OR (status = 'EXECUTED'    AND approved_by IS NOT NULL AND approval_fingerprint IS NOT NULL AND executed_by IS NOT NULL AND rejected_by IS NULL)
    OR (status = 'REJECTED'    AND approved_by IS NOT NULL AND approval_fingerprint IS NOT NULL AND executed_by IS NULL AND rejected_by IS NOT NULL)
    OR (status = 'INVALIDATED' AND executed_by IS NULL AND rejected_by IS NULL)),
  CONSTRAINT person_unmerge_ops_rejected_check CHECK ((status = 'REJECTED') = (rejected_by IS NOT NULL AND rejected_at IS NOT NULL AND length(btrim(rejection_reason)) >= 3)),
  CONSTRAINT person_unmerge_ops_invalidated_check CHECK ((status = 'INVALIDATED') = (invalidated_reason IS NOT NULL AND length(btrim(invalidated_reason)) >= 3))
);
-- one open unmerge per merge operation (a duplicate request under another key is refused), one executed unmerge per merge operation
CREATE UNIQUE INDEX person_unmerge_ops_open_merge_uq ON core.person_unmerge_operations (tenant_id, merge_operation_id) WHERE status IN ('PROPOSED','APPROVED');
CREATE UNIQUE INDEX person_unmerge_ops_live_merge_uq ON core.person_unmerge_operations (tenant_id, merge_operation_id) WHERE status = 'EXECUTED';

-- The two person columns are evidence of which persons were unmerged: history, never moved, never rewritten (registry rule of 0012).
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES
  ('core', 'person_unmerge_operations', 'source_person_id', 'IMMUTABLE_HISTORICAL', 'Evidence of which person was restored by an unmerge; never moved, never rewritten.'),
  ('core', 'person_unmerge_operations', 'target_person_id', 'IMMUTABLE_HISTORICAL', 'Evidence of which person the source had been merged into; never moved, never rewritten.');

-- ---------------------------------------------------------------- fingerprint of one unmerge operation
-- What the approver saw: the exact operation (merge operation, source, target, reason), the state of the merge, both persons (through
-- updated_at too) and the set of ledger rows still to restore. Any change makes the stored approval fingerprint stale.
CREATE FUNCTION core.person_unmerge_fingerprint(p_tenant uuid, p_unmerge uuid) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT md5(concat_ws('#',
    u.merge_operation_id::text, u.source_person_id::text, u.target_person_id::text, md5(u.reason),
    m.status, coalesce(m.merge_id::text, ''),
    core.person_merge_fingerprint(p_tenant, u.source_person_id, u.target_person_id),
    (SELECT count(*)::text || ':' || coalesce(md5(string_agg(g.registry_id::text || '/' || g.row_id::text, ',' ORDER BY g.registry_id, g.row_id)), '')
       FROM core.person_merge_relationships g
      WHERE g.tenant_id = p_tenant AND g.operation_id = u.merge_operation_id AND g.restored_at IS NULL)))
    FROM core.person_unmerge_operations u
    JOIN core.person_merge_operations m ON m.tenant_id = u.tenant_id AND m.id = u.merge_operation_id
   WHERE u.tenant_id = p_tenant AND u.id = p_unmerge
$$;

-- ---------------------------------------------------------------- guard of the unmerge operation
CREATE FUNCTION core.person_unmerge_operations_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  m core.person_merge_operations%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this unmerge operation' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'PROPOSED' THEN
      RAISE EXCEPTION 'an unmerge operation starts PROPOSED' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    PERFORM core.require_person_merge_actor(NEW.proposed_by);
    SELECT * INTO m FROM core.person_merge_operations WHERE tenant_id = NEW.tenant_id AND id = NEW.merge_operation_id;
    IF NOT FOUND OR m.status <> 'EXECUTED' THEN
      RAISE EXCEPTION 'an unmerge needs an EXECUTED merge operation of this tenant' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.source_person_id <> m.source_person_id OR NEW.target_person_id <> m.target_person_id THEN
      RAISE EXCEPTION 'the source and target of an unmerge are those of the merge it reverses' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE
  IF OLD.status IN ('EXECUTED', 'REJECTED', 'INVALIDATED') THEN
    RAISE EXCEPTION 'a % unmerge operation is final', OLD.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.merge_operation_id <> OLD.merge_operation_id OR NEW.source_person_id <> OLD.source_person_id OR NEW.target_person_id <> OLD.target_person_id
     OR NEW.reason <> OLD.reason OR NEW.idempotency_key <> OLD.idempotency_key OR NEW.proposed_by <> OLD.proposed_by
     OR NEW.proposed_at <> OLD.proposed_at OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'the merge operation, source, target, reason and proposer of an unmerge never change; a new operation needs a new proposal' USING ERRCODE = 'integrity_constraint_violation';
  END IF;

  IF OLD.status = 'PROPOSED' AND NEW.status = 'APPROVED' THEN
    PERFORM core.require_person_merge_actor(NEW.approved_by);
    IF NEW.approved_by = OLD.proposed_by THEN
      RAISE EXCEPTION 'the approver must differ from the proposer' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT * INTO m FROM core.person_merge_operations WHERE tenant_id = NEW.tenant_id AND id = NEW.merge_operation_id;
    IF NOT FOUND OR m.status <> 'EXECUTED' THEN
      RAISE EXCEPTION 'only the unmerge of an EXECUTED merge operation can be approved' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.approved_at := now();
    NEW.approval_fingerprint := core.person_unmerge_fingerprint(NEW.tenant_id, NEW.id);
  ELSIF OLD.status = 'APPROVED' AND NEW.status = 'EXECUTED' THEN
    PERFORM core.require_person_merge_actor(NEW.executed_by);
    IF NEW.executed_by = OLD.proposed_by OR NEW.executed_by = OLD.approved_by THEN
      RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.approval_fingerprint IS DISTINCT FROM OLD.approval_fingerprint THEN
      RAISE EXCEPTION 'the approval fingerprint never changes' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    -- the merge operation was reversed by this executor, under this approval, a moment ago in the same transaction
    SELECT * INTO m FROM core.person_merge_operations WHERE tenant_id = NEW.tenant_id AND id = NEW.merge_operation_id;
    IF NOT FOUND OR m.status <> 'REVERSED' OR m.reversed_by IS DISTINCT FROM NEW.executed_by OR m.reversal_reason IS DISTINCT FROM OLD.reason THEN
      RAISE EXCEPTION 'an executed unmerge needs its merge operation reversed by the same executor' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.executed_at := now();
  ELSIF OLD.status = 'APPROVED' AND NEW.status = 'REJECTED' THEN
    PERFORM core.require_person_merge_actor(NEW.rejected_by);
    IF NEW.rejected_by = OLD.proposed_by OR NEW.rejected_by = OLD.approved_by THEN
      RAISE EXCEPTION 'whoever rejects an approved unmerge at execution must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.rejected_at := now();
  ELSIF OLD.status IN ('PROPOSED', 'APPROVED') AND NEW.status = 'INVALIDATED' THEN
    IF core.current_actor_id() IS NULL THEN
      RAISE EXCEPTION 'no session actor' USING ERRCODE = 'insufficient_privilege';
    END IF;
    PERFORM core.require_person_merge_actor(core.current_actor_id());
  ELSE
    RAISE EXCEPTION 'unmerge operation transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;

  -- every column that is not the point of this transition stays as it was
  IF (NEW.approved_by IS DISTINCT FROM OLD.approved_by OR NEW.approved_at IS DISTINCT FROM OLD.approved_at
      OR NEW.approval_fingerprint IS DISTINCT FROM OLD.approval_fingerprint) AND NOT (OLD.status = 'PROPOSED' AND NEW.status = 'APPROVED') THEN
    RAISE EXCEPTION 'the approval fields change only when the unmerge is approved' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF (NEW.executed_by IS DISTINCT FROM OLD.executed_by OR NEW.executed_at IS DISTINCT FROM OLD.executed_at)
     AND NOT (OLD.status = 'APPROVED' AND NEW.status = 'EXECUTED') THEN
    RAISE EXCEPTION 'the execution fields change only when the unmerge is executed' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF (NEW.rejected_by IS DISTINCT FROM OLD.rejected_by OR NEW.rejected_at IS DISTINCT FROM OLD.rejected_at OR NEW.rejection_reason IS DISTINCT FROM OLD.rejection_reason)
     AND NOT (OLD.status = 'APPROVED' AND NEW.status = 'REJECTED') THEN
    RAISE EXCEPTION 'the rejection fields change only when the unmerge is rejected' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.invalidated_reason IS DISTINCT FROM OLD.invalidated_reason AND NEW.status <> 'INVALIDATED' THEN
    RAISE EXCEPTION 'an invalidation reason belongs to an INVALIDATED unmerge' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER person_unmerge_operations_guard BEFORE INSERT OR UPDATE ON core.person_unmerge_operations FOR EACH ROW EXECUTE FUNCTION core.person_unmerge_operations_guard();
CREATE TRIGGER person_unmerge_operations_no_delete BEFORE DELETE ON core.person_unmerge_operations FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER person_unmerge_operations_tenant_immutable BEFORE UPDATE ON core.person_unmerge_operations FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();

-- ---------------------------------------------------------------- the merge operation can be reversed only through an approved unmerge
-- Copy of the 0013 guard; the only change is the EXECUTED -> REVERSED branch (it used to check the session actor and nothing else).
CREATE OR REPLACE FUNCTION core.person_merge_operations_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
  u core.person_unmerge_operations%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this merge operation' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'PROPOSED' THEN
      RAISE EXCEPTION 'a merge operation starts PROPOSED' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    PERFORM core.require_person_merge_actor(NEW.proposed_by);
    SELECT count(*) = 2 INTO v_ok FROM core.persons
     WHERE tenant_id = NEW.tenant_id AND id IN (NEW.source_person_id, NEW.target_person_id) AND status = 'ACTIVE';
    IF NOT v_ok OR NEW.source_person_id = NEW.target_person_id THEN
      RAISE EXCEPTION 'two different ACTIVE persons of this tenant are needed' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM core.persons WHERE tenant_id = NEW.tenant_id AND merged_into = NEW.source_person_id) THEN
      RAISE EXCEPTION 'ambiguous merge chain: other persons are already merged into the source person' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE
  IF OLD.status IN ('INVALIDATED', 'REVERSED') THEN
    RAISE EXCEPTION 'a % merge operation is final', OLD.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.source_person_id <> OLD.source_person_id OR NEW.target_person_id <> OLD.target_person_id OR NEW.reason <> OLD.reason
     OR NEW.idempotency_key <> OLD.idempotency_key OR NEW.proposed_by <> OLD.proposed_by OR NEW.proposed_at <> OLD.proposed_at
     OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'the source, target, reason and proposer of a merge operation never change; a new operation needs a new proposal' USING ERRCODE = 'integrity_constraint_violation';
  END IF;

  IF OLD.status = 'PROPOSED' AND NEW.status = 'APPROVED' THEN
    PERFORM core.require_person_merge_actor(NEW.approved_by);
    IF NEW.approved_by = OLD.proposed_by THEN
      RAISE EXCEPTION 'the approver must differ from the proposer' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.approved_at := now();
    NEW.approval_fingerprint := core.person_merge_fingerprint(NEW.tenant_id, NEW.source_person_id, NEW.target_person_id);
  ELSIF OLD.status = 'APPROVED' AND NEW.status = 'EXECUTED' THEN
    PERFORM core.require_person_merge_actor(NEW.executed_by);
    IF NEW.executed_by = OLD.proposed_by OR NEW.executed_by = OLD.approved_by THEN
      RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    -- the fingerprint is checked when the merge record is written (person_merges_guard), before the merge itself touches the persons
    IF NEW.approval_fingerprint IS DISTINCT FROM OLD.approval_fingerprint THEN
      RAISE EXCEPTION 'the approval fingerprint never changes' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.merge_id IS NULL OR NOT EXISTS (SELECT 1 FROM core.person_merges m
                                            WHERE m.id = NEW.merge_id AND m.tenant_id = NEW.tenant_id AND m.merged_id = NEW.source_person_id
                                              AND m.survivor_id = NEW.target_person_id AND m.merged_by = NEW.executed_by) THEN
      RAISE EXCEPTION 'an executed operation names its own merge record' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.executed_at := now();
  ELSIF OLD.status IN ('PROPOSED', 'APPROVED') AND NEW.status = 'INVALIDATED' THEN
    IF core.current_actor_id() IS NULL THEN
      RAISE EXCEPTION 'no session actor' USING ERRCODE = 'insufficient_privilege';
    END IF;
    PERFORM core.require_person_merge_actor(core.current_actor_id());
  ELSIF OLD.status = 'EXECUTED' AND NEW.status = 'REVERSED' THEN
    PERFORM core.require_person_merge_actor(NEW.reversed_by);
    -- THE CHANGE (0015): a reversal exists only under an APPROVED unmerge operation for exactly this merge, executed by a third person,
    -- whose approval still matches the state it was given for. The caller locks the unmerge row first (person_unmerge_execute).
    SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = OLD.tenant_id AND merge_operation_id = OLD.id AND status = 'APPROVED';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'a merge is reversed only under an APPROVED unmerge operation for exactly this merge' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.reversed_by = u.proposed_by OR NEW.reversed_by = u.approved_by THEN
      RAISE EXCEPTION 'the reversing person must differ from the proposer and the approver of the unmerge' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.reversal_reason IS DISTINCT FROM u.reason THEN
      RAISE EXCEPTION 'the reversal reason is the reason of the approved unmerge operation' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF core.person_unmerge_fingerprint(OLD.tenant_id, u.id) IS DISTINCT FROM u.approval_fingerprint THEN
      RAISE EXCEPTION 'the merge or its persons changed after the unmerge was approved; the approval is no longer valid' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    NEW.reversed_at := now();
  ELSIF OLD.status = 'EXECUTED' AND NEW.status = 'EXECUTED' THEN
    PERFORM core.require_person_merge_actor(core.current_actor_id());
  ELSE
    RAISE EXCEPTION 'merge operation transition % -> % is not allowed', OLD.status, NEW.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;

  -- every column that is not the point of this transition stays as it was
  IF (NEW.approved_by IS DISTINCT FROM OLD.approved_by OR NEW.approved_at IS DISTINCT FROM OLD.approved_at
      OR NEW.approval_fingerprint IS DISTINCT FROM OLD.approval_fingerprint) AND NOT (OLD.status = 'PROPOSED' AND NEW.status = 'APPROVED') THEN
    RAISE EXCEPTION 'the approval fields change only when the operation is approved' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF (NEW.executed_by IS DISTINCT FROM OLD.executed_by OR NEW.executed_at IS DISTINCT FROM OLD.executed_at OR NEW.merge_id IS DISTINCT FROM OLD.merge_id)
     AND NOT (OLD.status = 'APPROVED' AND NEW.status = 'EXECUTED') THEN
    RAISE EXCEPTION 'the execution fields change only when the operation is executed' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF (NEW.reversed_by IS DISTINCT FROM OLD.reversed_by OR NEW.reversed_at IS DISTINCT FROM OLD.reversed_at OR NEW.reversal_reason IS DISTINCT FROM OLD.reversal_reason)
     AND NOT (OLD.status = 'EXECUTED' AND NEW.status = 'REVERSED') THEN
    RAISE EXCEPTION 'the reversal fields change only when the operation is reversed' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF (NEW.reversal_blocked_reason IS DISTINCT FROM OLD.reversal_blocked_reason OR NEW.reversal_blocked_at IS DISTINCT FROM OLD.reversal_blocked_at)
     AND OLD.status <> 'EXECUTED' THEN
    RAISE EXCEPTION 'a reversal can be blocked only for an EXECUTED operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.invalidated_reason IS DISTINCT FROM OLD.invalidated_reason AND NEW.status <> 'INVALIDATED' THEN
    RAISE EXCEPTION 'an invalidation reason belongs to an INVALIDATED operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------- a REVERSED merge cannot be committed half done
-- Deferred to commit: the merge operation is REVERSED only together with an EXECUTED unmerge operation, every ledger row restored and the
-- source person ACTIVE again. Together with the guard above this makes a direct UPDATE to REVERSED useless on its own.
CREATE FUNCTION core.person_merge_reversal_consistency() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  IF NOT EXISTS (SELECT 1 FROM core.person_unmerge_operations u
                  WHERE u.tenant_id = NEW.tenant_id AND u.merge_operation_id = NEW.id AND u.status = 'EXECUTED' AND u.executed_by = NEW.reversed_by) THEN
    RAISE EXCEPTION 'a reversed merge needs its executed unmerge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF EXISTS (SELECT 1 FROM core.person_merge_relationships g WHERE g.tenant_id = NEW.tenant_id AND g.operation_id = NEW.id AND g.restored_at IS NULL) THEN
    RAISE EXCEPTION 'a reversed merge has every moved row restored' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = NEW.tenant_id AND p.id = NEW.source_person_id AND p.status = 'ACTIVE' AND p.merged_into IS NULL) THEN
    RAISE EXCEPTION 'a reversed merge has its source person ACTIVE again' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER person_merge_reversal_consistency AFTER UPDATE ON core.person_merge_operations DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW WHEN (NEW.status = 'REVERSED' AND OLD.status IS DISTINCT FROM 'REVERSED') EXECUTE FUNCTION core.person_merge_reversal_consistency();

-- ---------------------------------------------------------------- RLS
ALTER TABLE core.person_unmerge_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.person_unmerge_operations FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.person_unmerge_operations FOR ALL TO app_runtime
  USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id());

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.person_unmerge_operations FROM PUBLIC;
GRANT SELECT, INSERT ON core.person_unmerge_operations TO app_runtime;
GRANT UPDATE (status, approved_by, approved_at, approval_fingerprint, executed_by, executed_at, rejected_by, rejected_at, rejection_reason,
              invalidated_reason) ON core.person_unmerge_operations TO app_runtime;
REVOKE ALL ON FUNCTION core.person_unmerge_fingerprint(uuid, uuid), core.person_unmerge_operations_guard(), core.person_merge_reversal_consistency() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.person_unmerge_fingerprint(uuid, uuid) TO app_runtime;

RESET ROLE;
