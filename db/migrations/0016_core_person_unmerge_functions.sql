-- 0016_core_person_unmerge_functions.sql: Phase 1C dose 1C-4, review remediation (owner authorisation item 1).
-- The four functions that drive an unmerge operation (0015) and the retirement of the single-call core.person_unmerge(uuid, text),
-- which needed person.merge only. All are SECURITY INVOKER (RLS and the guards apply to every statement) and take the actor from the
-- session (core.set_actor), never from an argument. One call = one transaction of the caller.
--   person_unmerge_propose  (proposer)  names the EXECUTED merge operation; idempotent per key
--   person_unmerge_approve  (approver)  binds the approval to a fingerprint of the exact operation and the state it will change
--   person_unmerge_execute  (executor)  the exact approved operation only. Returns REVERSED, ALREADY_REVERSED, INVALIDATED (the approval no
--                                       longer matches: nothing is changed, a new proposal and approval are needed) or REJECTED (the state is
--                                       not safe to restore: nothing is changed except the evidence on both operations and the audit row)
--   person_unmerge_cancel   closes an open unmerge operation (INVALIDATED)
-- The corrective workflow for a REJECTED unmerge is NOT built (it needs its own authorisation). Financial and clinical history is never
-- rewritten: only ledger rows (REPOINTABLE registry rows moved by the merge) are put back, and consent is never touched or created.
SET ROLE app_migrator;

CREATE FUNCTION core.person_unmerge_propose(p_merge_operation uuid, p_reason text, p_key text) RETURNS uuid
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  m core.person_merge_operations%ROWTYPE;
  u core.person_unmerge_operations%ROWTYPE;
  v_id uuid;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = v_tenant AND idempotency_key = p_key;
  IF FOUND THEN
    IF u.merge_operation_id <> p_merge_operation OR u.proposed_by <> v_actor OR u.reason <> p_reason THEN
      RAISE EXCEPTION 'this idempotency key was used for a different unmerge request' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN u.id;
  END IF;
  SELECT * INTO m FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = p_merge_operation;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  BEGIN
    INSERT INTO core.person_unmerge_operations (tenant_id, merge_operation_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by)
      VALUES (v_tenant, m.id, m.source_person_id, m.target_person_id, p_reason, p_key, v_actor) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = v_tenant AND idempotency_key = p_key;
    IF FOUND AND u.merge_operation_id = p_merge_operation AND u.proposed_by = v_actor AND u.reason = p_reason THEN
      RETURN u.id;
    END IF;
    RAISE;
  END;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_proposed', 'person', m.target_person_id,
            jsonb_build_object('unmerge_operation_id', v_id, 'merge_operation_id', m.id, 'restored_person_id', m.source_person_id, 'reason', p_reason));
  RETURN v_id;
END $$;

CREATE FUNCTION core.person_unmerge_approve(p_unmerge uuid) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  u core.person_unmerge_operations%ROWTYPE;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = v_tenant AND id = p_unmerge FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown unmerge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF u.status = 'APPROVED' AND u.approved_by = v_actor THEN
    RETURN 'APPROVED';
  END IF;
  IF u.status <> 'PROPOSED' THEN
    RAISE EXCEPTION 'only a PROPOSED unmerge operation can be approved (this one is %)', u.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  -- both persons are locked in id order so the fingerprint taken by the guard is of a state nobody changes meanwhile
  PERFORM 1 FROM core.persons WHERE tenant_id = v_tenant AND id IN (u.source_person_id, u.target_person_id) ORDER BY id FOR UPDATE;
  UPDATE core.person_unmerge_operations SET status = 'APPROVED', approved_by = v_actor WHERE tenant_id = v_tenant AND id = p_unmerge;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_approved', 'person', u.target_person_id,
            jsonb_build_object('unmerge_operation_id', u.id, 'merge_operation_id', u.merge_operation_id, 'proposed_by', u.proposed_by));
  RETURN 'APPROVED';
END $$;

CREATE FUNCTION core.person_unmerge_cancel(p_unmerge uuid, p_reason text) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  u core.person_unmerge_operations%ROWTYPE;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = v_tenant AND id = p_unmerge FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown unmerge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF u.status = 'INVALIDATED' THEN
    RETURN 'ALREADY_INVALIDATED';
  END IF;
  IF u.status NOT IN ('PROPOSED', 'APPROVED') THEN
    RAISE EXCEPTION 'only an open unmerge operation can be cancelled (this one is %)', u.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  UPDATE core.person_unmerge_operations SET status = 'INVALIDATED', invalidated_reason = p_reason WHERE tenant_id = v_tenant AND id = p_unmerge;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_invalidated', 'person', u.target_person_id,
            jsonb_build_object('unmerge_operation_id', u.id, 'reason', p_reason));
  RETURN 'INVALIDATED';
END $$;

CREATE FUNCTION core.person_unmerge_execute(p_unmerge uuid) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  u core.person_unmerge_operations%ROWTYPE;
  o core.person_merge_operations%ROWTYPE;
  s core.persons%ROWTYPE;
  t core.persons%ROWTYPE;
  l RECORD;
  v_cur text;
  v_blockers text[] := ARRAY[]::text[];
  v_n bigint;
  v_restored integer := 0;
  v_why text;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  -- the unmerge row serialises every caller of the same operation; then the merge row; then both persons in id order
  SELECT * INTO u FROM core.person_unmerge_operations WHERE tenant_id = v_tenant AND id = p_unmerge FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown unmerge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF u.status = 'EXECUTED' THEN
    RETURN 'ALREADY_REVERSED';
  END IF;
  IF u.status = 'REJECTED' THEN
    RETURN 'REJECTED';
  END IF;
  IF u.status <> 'APPROVED' THEN
    RAISE EXCEPTION 'only an APPROVED unmerge operation can be executed (this one is %)', u.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF v_actor = u.proposed_by OR v_actor = u.approved_by THEN
    RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = u.merge_operation_id FOR UPDATE;
  PERFORM 1 FROM core.persons WHERE tenant_id = v_tenant AND id IN (u.source_person_id, u.target_person_id) ORDER BY id FOR UPDATE;

  -- 1. is this still the exact operation that was approved? a changed person, merge or ledger set INVALIDATES the approval
  IF o.id IS NULL OR o.status <> 'EXECUTED' THEN
    v_why :='the merge operation is no longer EXECUTED; a new proposal and approval are required';
  ELSIF core.person_unmerge_fingerprint(v_tenant, u.id) IS DISTINCT FROM u.approval_fingerprint THEN
    v_why := 'the merge or a person changed after the approval; a new proposal and approval are required';
  END IF;
  IF v_why IS NOT NULL THEN
    UPDATE core.person_unmerge_operations SET status = 'INVALIDATED', invalidated_reason = v_why WHERE tenant_id = v_tenant AND id = u.id;
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
      VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_invalidated', 'person', u.target_person_id,
              jsonb_build_object('unmerge_operation_id', u.id, 'reason', 'material change after approval'));
    RETURN 'INVALIDATED';
  END IF;

  SELECT * INTO s FROM core.persons WHERE tenant_id = v_tenant AND id = u.source_person_id;
  SELECT * INTO t FROM core.persons WHERE tenant_id = v_tenant AND id = u.target_person_id;

  -- 2. is the state the merge left still the state? any other answer makes the reversal ambiguous
  IF s.status <> 'MERGED' OR s.merged_into IS DISTINCT FROM u.target_person_id THEN
    v_blockers := v_blockers || 'the source person is no longer merged into the target person'::text;
  END IF;
  IF t.status <> 'ACTIVE' THEN
    v_blockers := v_blockers || 'the target person is no longer ACTIVE (it was merged away or changed)'::text;
  END IF;
  IF s.phone_e164 IS NOT NULL AND EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = v_tenant AND p.id <> s.id AND p.status = 'ACTIVE' AND p.phone_e164 = s.phone_e164) THEN
    v_blockers := v_blockers || 'another ACTIVE person now holds the phone number of the source person'::text;
  END IF;
  -- 3. every row the merge moved must still sit exactly where the merge put it
  FOR l IN SELECT g.row_id, r.ref_schema, r.ref_table, r.ref_column, r.pk_column
             FROM core.person_merge_relationships g JOIN core.person_relationship_registry r ON r.id = g.registry_id
            WHERE g.tenant_id = v_tenant AND g.operation_id = o.id AND g.restored_at IS NULL
            ORDER BY r.ref_schema, r.ref_table, r.ref_column, g.row_id LOOP
    EXECUTE format('SELECT %1$I::text FROM %2$I.%3$I WHERE tenant_id = $1 AND %4$I = $2 FOR UPDATE', l.ref_column, l.ref_schema, l.ref_table, l.pk_column)
      INTO v_cur USING v_tenant, l.row_id;
    IF v_cur IS NULL THEN
      v_blockers := v_blockers || format('row %s of %s.%s no longer exists', l.row_id, l.ref_schema, l.ref_table);
    ELSIF v_cur <> u.target_person_id::text THEN
      v_blockers := v_blockers || format('row %s of %s.%s was repointed after the merge', l.row_id, l.ref_schema, l.ref_table);
    END IF;
  END LOOP;

  IF array_length(v_blockers, 1) > 0 THEN
    -- reject, keep every piece of evidence, change nothing else
    UPDATE core.person_unmerge_operations
       SET status = 'REJECTED', rejected_by = v_actor, rejection_reason = array_to_string(v_blockers, '; ')
     WHERE tenant_id = v_tenant AND id = u.id;
    UPDATE core.person_merge_operations
       SET reversal_blocked_reason = array_to_string(v_blockers, '; '), reversal_blocked_at = now()
     WHERE tenant_id = v_tenant AND id = o.id;
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
      VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_rejected', 'person', u.target_person_id,
              jsonb_build_object('unmerge_operation_id', u.id, 'operation_id', o.id, 'blockers', to_jsonb(v_blockers), 'reason', u.reason));
    RETURN 'REJECTED';
  END IF;

  -- 4. reverse: the merge operation first (its guard demands this approved unmerge), then the rows, then the person, then this operation
  UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = v_actor, reversal_reason = u.reason WHERE tenant_id = v_tenant AND id = o.id;
  FOR l IN SELECT g.id AS ledger_id, g.row_id, r.ref_schema, r.ref_table, r.ref_column, r.pk_column
             FROM core.person_merge_relationships g JOIN core.person_relationship_registry r ON r.id = g.registry_id
            WHERE g.tenant_id = v_tenant AND g.operation_id = o.id AND g.restored_at IS NULL
            ORDER BY r.ref_schema, r.ref_table, r.ref_column, g.row_id LOOP
    EXECUTE format('UPDATE %1$I.%2$I SET %3$I = $3 WHERE tenant_id = $1 AND %4$I = $2 AND %3$I = $4', l.ref_schema, l.ref_table, l.ref_column, l.pk_column)
      USING v_tenant, l.row_id, u.source_person_id, u.target_person_id;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n <> 1 THEN
      RAISE EXCEPTION 'restoring row % of %.% changed % rows', l.row_id, l.ref_schema, l.ref_table, v_n USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    UPDATE core.person_merge_relationships SET restored_at = now() WHERE id = l.ledger_id;
    v_restored := v_restored + 1;
  END LOOP;
  UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE tenant_id = v_tenant AND id = u.source_person_id;
  UPDATE core.person_unmerge_operations SET status = 'EXECUTED', executed_by = v_actor WHERE tenant_id = v_tenant AND id = u.id;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.unmerged', 'person', u.target_person_id,
            jsonb_build_object('unmerge_operation_id', u.id, 'operation_id', o.id, 'merge_id', o.merge_id, 'restored_person_id', u.source_person_id,
                               'reason', u.reason, 'proposed_by', u.proposed_by, 'approved_by', u.approved_by, 'relationships_restored', v_restored));
  RETURN 'REVERSED';
END $$;

-- ---------------------------------------------------------------- retire the single-call reversal of 0014
DROP FUNCTION core.person_unmerge(uuid, text);

REVOKE ALL ON FUNCTION core.person_unmerge_propose(uuid, text, text), core.person_unmerge_approve(uuid), core.person_unmerge_cancel(uuid, text),
  core.person_unmerge_execute(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.person_unmerge_propose(uuid, text, text), core.person_unmerge_approve(uuid), core.person_unmerge_cancel(uuid, text),
  core.person_unmerge_execute(uuid) TO app_runtime;

RESET ROLE;
