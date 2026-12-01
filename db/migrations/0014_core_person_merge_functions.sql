-- 0014_core_person_merge_functions.sql: Phase 1C dose 1C-4, owner authorisation of 2026-12-01 (items 2, 4 and 5).
-- The five functions that drive a merge operation. All are SECURITY INVOKER (RLS and the guards of 0013 apply to every statement) and
-- take the actor from the session (core.set_actor), never from an argument. One call = one transaction of the caller.
--   person_merge_propose  (proposer)  idempotent per key: the same key and request returns the same operation, a different request is refused
--   person_merge_approve  (approver)  binds the approval to a fingerprint of both persons
--   person_merge_execute  (executor)  the exact approved operation only; a changed person INVALIDATES the approval and returns 'INVALIDATED';
--                                     a second call returns 'ALREADY_EXECUTED' and changes nothing
--   person_merge_cancel   closes an open operation (INVALIDATED)
--   person_unmerge        controlled reversal: restores the person and every ledger row when that is safe; otherwise it REJECTS, keeps the
--                         evidence (blocked reason on the operation, audit row) and moves nothing. The separately authorised corrective
--                         workflow for a rejected reversal is NOT built (open point).
-- Only REPOINTABLE registry rows are moved, by key, with the rows locked in key order and the count checked: a merge never updates a
-- foreign key blindly. Financial, clinical and historical relationships stay on the original person. Consent is never touched.
-- Domain tables registered as REPOINTABLE must give app_runtime SELECT and UPDATE(person column) and carry their own tenant policy.
SET ROLE app_migrator;

CREATE FUNCTION core.person_merge_propose(p_source uuid, p_target uuid, p_reason text, p_key text) RETURNS uuid
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  o core.person_merge_operations%ROWTYPE;
  v_id uuid;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND idempotency_key = p_key;
  IF FOUND THEN
    IF o.source_person_id <> p_source OR o.target_person_id <> p_target OR o.proposed_by <> v_actor THEN
      RAISE EXCEPTION 'this idempotency key was used for a different merge request' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN o.id;
  END IF;
  BEGIN
    INSERT INTO core.person_merge_operations (tenant_id, source_person_id, target_person_id, reason, idempotency_key, proposed_by)
      VALUES (v_tenant, p_source, p_target, p_reason, p_key, v_actor) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND idempotency_key = p_key;
    IF FOUND AND o.source_person_id = p_source AND o.target_person_id = p_target AND o.proposed_by = v_actor THEN
      RETURN o.id;
    END IF;
    RAISE;
  END;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.merge_proposed', 'person', p_target,
            jsonb_build_object('operation_id', v_id, 'source_person_id', p_source, 'reason', p_reason));
  RETURN v_id;
END $$;

CREATE FUNCTION core.person_merge_approve(p_operation uuid) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  o core.person_merge_operations%ROWTYPE;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = p_operation FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF o.status = 'APPROVED' AND o.approved_by = v_actor THEN
    RETURN 'APPROVED';
  END IF;
  IF o.status <> 'PROPOSED' THEN
    RAISE EXCEPTION 'only a PROPOSED operation can be approved (this one is %)', o.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  UPDATE core.person_merge_operations SET status = 'APPROVED', approved_by = v_actor WHERE tenant_id = v_tenant AND id = p_operation;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.merge_approved', 'person', o.target_person_id,
            jsonb_build_object('operation_id', o.id, 'source_person_id', o.source_person_id));
  RETURN 'APPROVED';
END $$;

CREATE FUNCTION core.person_merge_cancel(p_operation uuid, p_reason text) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  o core.person_merge_operations%ROWTYPE;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = p_operation FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF o.status = 'INVALIDATED' THEN
    RETURN 'ALREADY_INVALIDATED';
  END IF;
  IF o.status NOT IN ('PROPOSED', 'APPROVED') THEN
    RAISE EXCEPTION 'only an open operation can be cancelled (this one is %)', o.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  UPDATE core.person_merge_operations SET status = 'INVALIDATED', invalidated_reason = p_reason WHERE tenant_id = v_tenant AND id = p_operation;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.merge_invalidated', 'person', o.target_person_id,
            jsonb_build_object('operation_id', o.id, 'reason', p_reason));
  RETURN 'INVALIDATED';
END $$;

CREATE FUNCTION core.person_merge_execute(p_operation uuid) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  o core.person_merge_operations%ROWTYPE;
  r core.person_relationship_registry%ROWTYPE;
  v_ids uuid[];
  v_n bigint;
  v_moved integer := 0;
  v_merge uuid;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  -- the operation row serialises every caller of the same operation
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = p_operation FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF o.status = 'EXECUTED' THEN
    RETURN 'ALREADY_EXECUTED';
  END IF;
  IF o.status <> 'APPROVED' THEN
    RAISE EXCEPTION 'only an APPROVED operation can be executed (this one is %)', o.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF v_actor = o.proposed_by OR v_actor = o.approved_by THEN
    RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  -- both persons, always in id order: two operations that touch the same persons lock them in the same order
  PERFORM 1 FROM core.persons WHERE tenant_id = v_tenant AND id IN (o.source_person_id, o.target_person_id) ORDER BY id FOR UPDATE;
  IF core.person_merge_fingerprint(v_tenant, o.source_person_id, o.target_person_id) IS DISTINCT FROM o.approval_fingerprint THEN
    UPDATE core.person_merge_operations
       SET status = 'INVALIDATED', invalidated_reason = 'a person changed after the approval; a new proposal and approval are required'
     WHERE tenant_id = v_tenant AND id = o.id;
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
      VALUES (v_tenant, 'USER', v_actor, 'person.merge_invalidated', 'person', o.target_person_id,
              jsonb_build_object('operation_id', o.id, 'reason', 'material change after approval'));
    RETURN 'INVALIDATED';
  END IF;

  INSERT INTO core.person_merges (tenant_id, survivor_id, merged_id, merged_by, reason)
    VALUES (v_tenant, o.target_person_id, o.source_person_id, v_actor, o.reason) RETURNING id INTO v_merge;
  UPDATE core.persons SET status = 'MERGED', merged_into = o.target_person_id WHERE tenant_id = v_tenant AND id = o.source_person_id;

  -- move only the REPOINTABLE relationships, registry order, rows locked in key order, every move recorded in the ledger
  FOR r IN SELECT * FROM core.person_relationship_registry WHERE classification = 'REPOINTABLE' ORDER BY ref_schema, ref_table, ref_column, id LOOP
    EXECUTE format('SELECT coalesce(array_agg(s.%1$I), ARRAY[]::uuid[]) FROM (SELECT %1$I FROM %2$I.%3$I WHERE tenant_id = $1 AND %4$I = $2 ORDER BY %1$I FOR UPDATE) s',
                   r.pk_column, r.ref_schema, r.ref_table, r.ref_column)
      INTO v_ids USING v_tenant, o.source_person_id;
    IF coalesce(array_length(v_ids, 1), 0) > 0 THEN
      INSERT INTO core.person_merge_relationships (tenant_id, operation_id, registry_id, row_id)
        SELECT v_tenant, o.id, r.id, x FROM unnest(v_ids) AS x;
      EXECUTE format('UPDATE %1$I.%2$I SET %3$I = $3 WHERE tenant_id = $1 AND %4$I = ANY($2) AND %3$I = $4', r.ref_schema, r.ref_table, r.ref_column, r.pk_column)
        USING v_tenant, v_ids, o.target_person_id, o.source_person_id;
      GET DIAGNOSTICS v_n = ROW_COUNT;
      IF v_n <> array_length(v_ids, 1) THEN
        RAISE EXCEPTION 'relationship transfer for %.% moved % of % rows', r.ref_schema, r.ref_table, v_n, array_length(v_ids, 1) USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      v_moved := v_moved + v_n;
    END IF;
  END LOOP;

  UPDATE core.person_merge_operations SET status = 'EXECUTED', executed_by = v_actor, merge_id = v_merge WHERE tenant_id = v_tenant AND id = o.id;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.merged', 'person', o.target_person_id,
            jsonb_build_object('merge_id', v_merge, 'operation_id', o.id, 'merged_id', o.source_person_id, 'reason', o.reason,
                               'proposed_by', o.proposed_by, 'approved_by', o.approved_by, 'relationships_moved', v_moved));
  RETURN 'EXECUTED';
END $$;

CREATE FUNCTION core.person_unmerge(p_operation uuid, p_reason text) RETURNS text
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_actor uuid := core.current_actor_id();
  o core.person_merge_operations%ROWTYPE;
  s core.persons%ROWTYPE;
  t core.persons%ROWTYPE;
  l RECORD;
  v_cur text;
  v_blockers text[] := ARRAY[]::text[];
  v_n bigint;
BEGIN
  PERFORM core.require_person_merge_actor(v_actor);
  IF p_reason IS NULL OR length(btrim(p_reason)) < 3 THEN
    RAISE EXCEPTION 'an unmerge needs a reason of at least three characters' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = v_tenant AND id = p_operation FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF o.status = 'REVERSED' THEN
    RETURN 'ALREADY_REVERSED';
  END IF;
  IF o.status <> 'EXECUTED' THEN
    RAISE EXCEPTION 'only an EXECUTED operation can be reversed (this one is %)', o.status USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  PERFORM 1 FROM core.persons WHERE tenant_id = v_tenant AND id IN (o.source_person_id, o.target_person_id) ORDER BY id FOR UPDATE;
  SELECT * INTO s FROM core.persons WHERE tenant_id = v_tenant AND id = o.source_person_id;
  SELECT * INTO t FROM core.persons WHERE tenant_id = v_tenant AND id = o.target_person_id;

  -- 1. is the state the merge left still the state? any other answer makes the reversal ambiguous
  IF s.status <> 'MERGED' OR s.merged_into IS DISTINCT FROM o.target_person_id THEN
    v_blockers := v_blockers || 'the source person is no longer merged into the target person'::text;
  END IF;
  IF t.status <> 'ACTIVE' THEN
    v_blockers := v_blockers || 'the target person is no longer ACTIVE (it was merged away or changed)'::text;
  END IF;
  IF s.phone_e164 IS NOT NULL AND EXISTS (SELECT 1 FROM core.persons p WHERE p.tenant_id = v_tenant AND p.id <> s.id AND p.status = 'ACTIVE' AND p.phone_e164 = s.phone_e164) THEN
    v_blockers := v_blockers || 'another ACTIVE person now holds the phone number of the source person'::text;
  END IF;
  -- 2. every row the merge moved must still sit exactly where the merge put it
  FOR l IN SELECT g.row_id, r.ref_schema, r.ref_table, r.ref_column, r.pk_column
             FROM core.person_merge_relationships g JOIN core.person_relationship_registry r ON r.id = g.registry_id
            WHERE g.tenant_id = v_tenant AND g.operation_id = o.id AND g.restored_at IS NULL
            ORDER BY r.ref_schema, r.ref_table, r.ref_column, g.row_id LOOP
    EXECUTE format('SELECT %1$I::text FROM %2$I.%3$I WHERE tenant_id = $1 AND %4$I = $2 FOR UPDATE', l.ref_column, l.ref_schema, l.ref_table, l.pk_column)
      INTO v_cur USING v_tenant, l.row_id;
    IF v_cur IS NULL THEN
      v_blockers := v_blockers || format('row %s of %s.%s no longer exists', l.row_id, l.ref_schema, l.ref_table);
    ELSIF v_cur <> o.target_person_id::text THEN
      v_blockers := v_blockers || format('row %s of %s.%s was repointed after the merge', l.row_id, l.ref_schema, l.ref_table);
    END IF;
  END LOOP;

  IF array_length(v_blockers, 1) > 0 THEN
    -- reject, keep every piece of evidence, change nothing else
    UPDATE core.person_merge_operations
       SET reversal_blocked_reason = array_to_string(v_blockers, '; '), reversal_blocked_at = now()
     WHERE tenant_id = v_tenant AND id = o.id;
    INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
      VALUES (v_tenant, 'USER', v_actor, 'person.unmerge_rejected', 'person', o.target_person_id,
              jsonb_build_object('operation_id', o.id, 'blockers', to_jsonb(v_blockers), 'reason', p_reason));
    RETURN 'REJECTED';
  END IF;

  UPDATE core.person_merge_operations SET status = 'REVERSED', reversed_by = v_actor, reversal_reason = p_reason WHERE tenant_id = v_tenant AND id = o.id;
  FOR l IN SELECT g.id AS ledger_id, g.row_id, r.ref_schema, r.ref_table, r.ref_column, r.pk_column
             FROM core.person_merge_relationships g JOIN core.person_relationship_registry r ON r.id = g.registry_id
            WHERE g.tenant_id = v_tenant AND g.operation_id = o.id AND g.restored_at IS NULL
            ORDER BY r.ref_schema, r.ref_table, r.ref_column, g.row_id LOOP
    EXECUTE format('UPDATE %1$I.%2$I SET %3$I = $3 WHERE tenant_id = $1 AND %4$I = $2 AND %3$I = $4', l.ref_schema, l.ref_table, l.ref_column, l.pk_column)
      USING v_tenant, l.row_id, o.source_person_id, o.target_person_id;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n <> 1 THEN
      RAISE EXCEPTION 'restoring row % of %.% changed % rows', l.row_id, l.ref_schema, l.ref_table, v_n USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    UPDATE core.person_merge_relationships SET restored_at = now() WHERE id = l.ledger_id;
  END LOOP;
  UPDATE core.persons SET status = 'ACTIVE', merged_into = NULL WHERE tenant_id = v_tenant AND id = o.source_person_id;
  INSERT INTO core.audit_log (tenant_id, actor_type, actor_id, action, resource_type, resource_id, details)
    VALUES (v_tenant, 'USER', v_actor, 'person.unmerged', 'person', o.target_person_id,
            jsonb_build_object('operation_id', o.id, 'merge_id', o.merge_id, 'restored_person_id', o.source_person_id, 'reason', p_reason));
  RETURN 'REVERSED';
END $$;

REVOKE ALL ON FUNCTION core.person_merge_propose(uuid, uuid, text, text), core.person_merge_approve(uuid), core.person_merge_cancel(uuid, text),
  core.person_merge_execute(uuid), core.person_unmerge(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.person_merge_propose(uuid, uuid, text, text), core.person_merge_approve(uuid), core.person_merge_cancel(uuid, text),
  core.person_merge_execute(uuid), core.person_unmerge(uuid, text) TO app_runtime;

RESET ROLE;
