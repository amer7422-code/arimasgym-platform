-- 0013_core_person_merge_workflow.sql: Phase 1C dose 1C-4, owner authorisation of 2026-12-01 (items 1, 2 and 4).
-- Replaces the 0011 merge_persons shortcut (any ACTIVE staff user, actor passed as an argument) with a controlled operation:
--   * the dedicated permission person.merge (sensitive, never inferred from another permission, never granted by seed_system_roles);
--   * a merge operation with THREE pairwise different people: proposer, approver, executor (CHECK constraints and trigger);
--   * the actor is the session actor set by core.set_actor() (like the tenant): a column naming someone else is refused;
--   * approval is bound to a fingerprint of both persons: any material change after approval stops the execution;
--   * one open operation per source person and one live merge per source person (duplicate and overlapping requests);
--   * a ledger of every row a merge moved (only REPOINTABLE registry rows), the evidence an unmerge needs.
-- The functions that drive the operation are in 0014. Database limit that remains (follow-up F-5): the database cannot authenticate who
-- calls core.set_actor(); the application must do it from the verified session.
SET ROLE app_migrator;

-- ---------------------------------------------------------------- the permission
INSERT INTO core.permissions (code, description, sensitive) VALUES
  ('person.merge', 'Propose, approve, execute and reverse the merge of two persons (every merge needs three different people)', true);

-- The owner role used to receive every code of the tenant ceiling. person.merge is excluded: it is granted only by an explicit
-- role_permissions row (sensitive roles only, inside the tenant ceiling), never by provisioning.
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
    JOIN (SELECT 'owner' AS system_key, code FROM core.permissions WHERE code <> 'person.merge'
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

-- ---------------------------------------------------------------- the session actor (transaction-local, like the tenant)
CREATE FUNCTION core.current_actor_id() RETURNS uuid
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT nullif(current_setting('app.actor_id', true), '')::uuid
$$;

CREATE FUNCTION core.set_actor(p_actor uuid) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'actor id must not be null' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  PERFORM set_config('app.actor_id', p_actor::text, true);
END $$;

-- Raises unless p_actor is the session actor, an ACTIVE staff user of the tenant, holding person.merge over the WHOLE tenant
-- (a branch-scoped assignment does not satisfy it: persons belong to the tenant).
CREATE FUNCTION core.require_person_merge_actor(p_actor uuid) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF core.current_tenant_id() IS NULL THEN
    RAISE EXCEPTION 'no tenant context' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_actor IS NULL OR core.current_actor_id() IS DISTINCT FROM p_actor THEN
    RAISE EXCEPTION 'the named person is not the session actor' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT core.has_permission(p_actor, 'person.merge', NULL) THEN
    RAISE EXCEPTION 'permission person.merge over the whole tenant is required' USING ERRCODE = 'insufficient_privilege';
  END IF;
END $$;

-- What both persons looked like when the approver saw them. Any change (name, phone, email, status, survivor, or any update at all,
-- through updated_at) changes the fingerprint and invalidates the approval.
CREATE FUNCTION core.person_merge_fingerprint(p_tenant uuid, p_source uuid, p_target uuid) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT md5(concat_ws('#',
    (SELECT concat_ws('|', id, status, coalesce(merged_into::text, ''), display_name, coalesce(phone_e164, ''), coalesce(email, ''),
                       extract(epoch FROM updated_at)::text) FROM core.persons WHERE tenant_id = p_tenant AND id = p_source),
    (SELECT concat_ws('|', id, status, coalesce(merged_into::text, ''), display_name, coalesce(phone_e164, ''), coalesce(email, ''),
                       extract(epoch FROM updated_at)::text) FROM core.persons WHERE tenant_id = p_tenant AND id = p_target)))
$$;

ALTER TABLE core.person_merges ADD CONSTRAINT person_merges_tenant_id_id_key UNIQUE (tenant_id, id);

-- ---------------------------------------------------------------- person_merge_operations
-- source =the person that will be MERGED away; target = the survivor. Terminal states: INVALIDATED and REVERSED.
CREATE TABLE core.person_merge_operations (
  id                      uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id               uuid NOT NULL REFERENCES core.tenants(id),
  source_person_id        uuid NOT NULL,
  target_person_id        uuid NOT NULL,
  reason                  text NOT NULL,
  idempotency_key         text NOT NULL,
  status                  text NOT NULL DEFAULT 'PROPOSED',
  proposed_by             uuid NOT NULL,
  proposed_at             timestamptz NOT NULL DEFAULT now(),
  approved_by             uuid,
  approved_at             timestamptz,
  approval_fingerprint    text,
  executed_by             uuid,
  executed_at             timestamptz,
  merge_id                uuid,
  reversed_by             uuid,
  reversed_at             timestamptz,
  reversal_reason         text,
  reversal_blocked_reason text,
  reversal_blocked_at     timestamptz,
  invalidated_reason      text,
  created_at              timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, id),
  UNIQUE (tenant_id, idempotency_key),
  FOREIGN KEY (tenant_id, source_person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, target_person_id) REFERENCES core.persons (tenant_id, id),
  FOREIGN KEY (tenant_id, proposed_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, approved_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, executed_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, reversed_by) REFERENCES core.users (tenant_id, id),
  FOREIGN KEY (tenant_id, merge_id) REFERENCES core.person_merges (tenant_id, id),
  CONSTRAINT person_merge_ops_status_check CHECK (status IN ('PROPOSED','APPROVED','EXECUTED','REVERSED','INVALIDATED')),
  CONSTRAINT person_merge_ops_distinct_check CHECK (source_person_id <> target_person_id),
  CONSTRAINT person_merge_ops_reason_check CHECK (length(btrim(reason)) BETWEEN 3 AND 1000),
  CONSTRAINT person_merge_ops_key_check CHECK (length(idempotency_key) BETWEEN 8 AND 120),
  -- separation of duties: the three people are pairwise different (each equality has its own named constraint)
  CONSTRAINT person_merge_ops_sod_proposer_approver_check CHECK (approved_by IS NULL OR approved_by <> proposed_by),
  CONSTRAINT person_merge_ops_sod_approver_executor_check CHECK (approved_by IS NULL OR executed_by IS NULL OR executed_by <> approved_by),
  CONSTRAINT person_merge_ops_sod_proposer_executor_check CHECK (executed_by IS NULL OR executed_by <> proposed_by),
  CONSTRAINT person_merge_ops_state_check CHECK (
       (status = 'PROPOSED'    AND approved_by IS NULL AND executed_by IS NULL AND merge_id IS NULL AND reversed_by IS NULL)
    OR (status = 'APPROVED'    AND approved_by IS NOT NULL AND approval_fingerprint IS NOT NULL AND executed_by IS NULL AND merge_id IS NULL AND reversed_by IS NULL)
    OR (status IN ('EXECUTED','REVERSED') AND approved_by IS NOT NULL AND approval_fingerprint IS NOT NULL AND executed_by IS NOT NULL AND merge_id IS NOT NULL)
    OR (status = 'INVALIDATED' AND executed_by IS NULL AND merge_id IS NULL AND reversed_by IS NULL)),
  CONSTRAINT person_merge_ops_reversed_check CHECK ((status = 'REVERSED') = (reversed_by IS NOT NULL AND reversed_at IS NOT NULL AND length(btrim(reversal_reason)) >= 3)),
  CONSTRAINT person_merge_ops_invalidated_check CHECK ((status = 'INVALIDATED') = (invalidated_reason IS NOT NULL AND length(btrim(invalidated_reason)) >= 3))
);
-- one open operation per source person (a duplicate request under another key is refused), one live merge per source person
CREATE UNIQUE INDEX person_merge_ops_open_source_uq ON core.person_merge_operations (tenant_id, source_person_id) WHERE status IN ('PROPOSED','APPROVED');
CREATE UNIQUE INDEX person_merge_ops_live_source_uq ON core.person_merge_operations (tenant_id, source_person_id) WHERE status = 'EXECUTED';

-- ---------------------------------------------------------------- person_merge_relationships (the ledger of moved rows)
CREATE TABLE core.person_merge_relationships (
  id             uuid PRIMARY KEY DEFAULT core.uuid_v7(),
  tenant_id      uuid NOT NULL REFERENCES core.tenants(id),
  operation_id   uuid NOT NULL,
  registry_id    uuid NOT NULL REFERENCES core.person_relationship_registry(id),
  row_id         uuid NOT NULL,
  transferred_at timestamptz NOT NULL DEFAULT now(),
  restored_at    timestamptz,
  FOREIGN KEY (tenant_id, operation_id) REFERENCES core.person_merge_operations (tenant_id, id),
  UNIQUE (tenant_id, operation_id, registry_id, row_id)
);

-- Relationships of the two new tables to persons are history (the evidence of what was merged); the ledger keeps no person column
-- of its own: the original owner is the operation's source person and the new owner its target person.
INSERT INTO core.person_relationship_registry (ref_schema, ref_table, ref_column, classification, handling) VALUES
  ('core', 'person_merge_operations', 'source_person_id', 'IMMUTABLE_HISTORICAL', 'Evidence of which person was merged away; never moved, never rewritten.'),
  ('core', 'person_merge_operations', 'target_person_id', 'IMMUTABLE_HISTORICAL', 'Evidence of which person survived; never moved, never rewritten.');

-- ---------------------------------------------------------------- the old uniqueness of person_merges is replaced
-- One merge per merged person was right while a merge could not be reversed. After an unmerge the same person may be merged again;
-- "one live merge per source" is now person_merge_ops_live_source_uq, and the person row itself (status MERGED) is the live state.
ALTER TABLE core.person_merges DROP CONSTRAINT person_merges_tenant_id_merged_id_key;

-- ---------------------------------------------------------------- guards
CREATE OR REPLACE FUNCTION core.persons_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'ACTIVE' THEN
      RAISE EXCEPTION 'a person is created ACTIVE; MERGED is reached only through a merge' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'MERGED' THEN
    IF NEW.status = 'ACTIVE' AND NEW.merged_into IS NULL AND NEW.display_name IS NOT DISTINCT FROM OLD.display_name
       AND NEW.phone_e164 IS NOT DISTINCT FROM OLD.phone_e164 AND NEW.email IS NOT DISTINCT FROM OLD.email THEN
      -- reactivation: only for a person whose merge operation has been REVERSED by an authorised unmerge
      IF NOT EXISTS (SELECT 1 FROM core.person_merge_operations o
                      WHERE o.tenant_id = OLD.tenant_id AND o.source_person_id = OLD.id AND o.target_person_id = OLD.merged_into AND o.status = 'REVERSED') THEN
        RAISE EXCEPTION 'a merged person is reactivated only by a reversed merge operation' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      RETURN NEW;
    END IF;
    IF NEW.display_name IS DISTINCT FROM OLD.display_name OR NEW.phone_e164 IS DISTINCT FROM OLD.phone_e164
       OR NEW.email IS DISTINCT FROM OLD.email OR NEW.status IS DISTINCT FROM OLD.status OR NEW.merged_into IS DISTINCT FROM OLD.merged_into THEN
      RAISE EXCEPTION 'a merged person cannot change; only a reversed merge operation reactivates it' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.status = 'MERGED' THEN
    IF NOT EXISTS (SELECT 1 FROM core.person_merge_operations o
                    WHERE o.tenant_id = NEW.tenant_id AND o.source_person_id = NEW.id AND o.target_person_id = NEW.merged_into AND o.status = 'APPROVED')
       OR NOT EXISTS (SELECT 1 FROM core.person_merges m
                       WHERE m.tenant_id = NEW.tenant_id AND m.merged_id = NEW.id AND m.survivor_id = NEW.merged_into) THEN
      RAISE EXCEPTION 'a person becomes MERGED only inside an approved merge operation with its person_merges record' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- A merge record exists only for an APPROVED operation, written by an executor who is neither the proposer nor the approver,
-- is the session actor and holds person.merge. Both persons are locked in id order (stable, deterministic locking).
CREATE OR REPLACE FUNCTION core.person_merges_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
  o core.person_merge_operations%ROWTYPE;
BEGIN
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this merge' USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM core.require_person_merge_actor(NEW.merged_by);
  PERFORM 1 FROM core.persons WHERE tenant_id = NEW.tenant_id AND id IN (NEW.survivor_id, NEW.merged_id) ORDER BY id FOR UPDATE;
  SELECT count(*) = 2 INTO v_ok FROM core.persons
   WHERE tenant_id = NEW.tenant_id AND id IN (NEW.survivor_id, NEW.merged_id) AND status = 'ACTIVE';
  IF NOT v_ok THEN
    RAISE EXCEPTION 'both persons must exist in this tenant and be ACTIVE' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF EXISTS (SELECT 1 FROM core.persons WHERE tenant_id = NEW.tenant_id AND merged_into = NEW.merged_id) THEN
    RAISE EXCEPTION 'ambiguous merge chain: other persons are already merged into the person being merged away' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  SELECT * INTO o FROM core.person_merge_operations
   WHERE tenant_id = NEW.tenant_id AND source_person_id = NEW.merged_id AND target_person_id = NEW.survivor_id AND status = 'APPROVED';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'a merge record needs an APPROVED merge operation for exactly this source and target' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF NEW.merged_by = o.proposed_by OR NEW.merged_by = o.approved_by THEN
    RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  -- any material change to either person after the approval invalidates it (both persons are locked and still untouched here)
  IF core.person_merge_fingerprint(NEW.tenant_id, o.source_person_id, o.target_person_id) IS DISTINCT FROM o.approval_fingerprint THEN
    RAISE EXCEPTION 'a person changed after the approval; the approval is no longer valid' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION core.person_merge_operations_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  v_ok boolean;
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

-- The ledger: written while the operation is APPROVED (by the executor), restored_at set once when it is REVERSED. No delete.
CREATE FUNCTION core.person_merge_relationships_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE
  v_tenant uuid := core.current_tenant_id();
  o core.person_merge_operations%ROWTYPE;
  r core.person_relationship_registry%ROWTYPE;
  v_found boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'core.person_merge_relationships is append-only (DELETE not allowed)' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF v_tenant IS NULL OR v_tenant <> NEW.tenant_id THEN
    RAISE EXCEPTION 'no tenant context for this ledger row' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO o FROM core.person_merge_operations WHERE tenant_id = NEW.tenant_id AND id = NEW.operation_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown merge operation' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  PERFORM core.require_person_merge_actor(core.current_actor_id());

  IF TG_OP = 'INSERT' THEN
    IF o.status <> 'APPROVED' THEN
      RAISE EXCEPTION 'relationships are recorded only while the operation is APPROVED and being executed' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF core.current_actor_id() = o.proposed_by OR core.current_actor_id() = o.approved_by THEN
      RAISE EXCEPTION 'the executor must differ from the proposer and the approver' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    SELECT * INTO r FROM core.person_relationship_registry WHERE id = NEW.registry_id;
    IF NOT FOUND OR r.classification <> 'REPOINTABLE' THEN
      RAISE EXCEPTION 'only a REPOINTABLE relationship is ever moved by a merge' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM %I.%I WHERE tenant_id = $1 AND %I = $2 AND %I = $3)', r.ref_schema, r.ref_table, r.pk_column, r.ref_column)
      INTO v_found USING NEW.tenant_id, NEW.row_id, o.source_person_id;
    IF NOT v_found THEN
      RAISE EXCEPTION 'the row recorded in the ledger does not belong to the source person' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE: only restored_at, once, while the operation is REVERSED
  IF NEW.tenant_id <> OLD.tenant_id OR NEW.operation_id <> OLD.operation_id OR NEW.registry_id <> OLD.registry_id
     OR NEW.row_id <> OLD.row_id OR NEW.transferred_at <> OLD.transferred_at OR OLD.restored_at IS NOT NULL OR NEW.restored_at IS NULL THEN
    RAISE EXCEPTION 'a ledger row changes only by setting restored_at once' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  IF o.status <> 'REVERSED' THEN
    RAISE EXCEPTION 'a ledger row is restored only while its operation is REVERSED' USING ERRCODE = 'integrity_constraint_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER person_merge_operations_guard BEFORE INSERT OR UPDATE ON core.person_merge_operations FOR EACH ROW EXECUTE FUNCTION core.person_merge_operations_guard();
CREATE TRIGGER person_merge_operations_no_delete BEFORE DELETE ON core.person_merge_operations FOR EACH ROW EXECUTE FUNCTION core.forbid_mutation();
CREATE TRIGGER person_merge_operations_tenant_immutable BEFORE UPDATE ON core.person_merge_operations FOR EACH ROW EXECUTE FUNCTION core.forbid_tenant_change();
CREATE TRIGGER person_merge_relationships_guard BEFORE INSERT OR UPDATE OR DELETE ON core.person_merge_relationships FOR EACH ROW EXECUTE FUNCTION core.person_merge_relationships_guard();

-- ---------------------------------------------------------------- RLS
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['person_merge_operations','person_merge_relationships'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE core.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY tenant_isolation ON core.%I FOR ALL TO app_runtime USING (tenant_id = core.current_tenant_id()) WITH CHECK (tenant_id = core.current_tenant_id())', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------- retire the 0011 shortcut
DROP FUNCTION core.merge_persons(uuid, uuid, uuid, text);

-- ---------------------------------------------------------------- grants (nothing to PUBLIC, nothing to platform_admin, no DELETE)
REVOKE ALL ON core.person_merge_operations, core.person_merge_relationships FROM PUBLIC;
GRANT SELECT, INSERT ON core.person_merge_operations, core.person_merge_relationships TO app_runtime;
GRANT UPDATE (status, approved_by, approved_at, approval_fingerprint, executed_by, executed_at, merge_id, reversed_by, reversed_at, reversal_reason,
              reversal_blocked_reason, reversal_blocked_at, invalidated_reason) ON core.person_merge_operations TO app_runtime;
GRANT UPDATE (restored_at) ON core.person_merge_relationships TO app_runtime;
REVOKE ALL ON FUNCTION core.current_actor_id(), core.set_actor(uuid), core.require_person_merge_actor(uuid), core.person_merge_fingerprint(uuid, uuid, uuid),
  core.person_merge_operations_guard(), core.person_merge_relationships_guard() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.current_actor_id(), core.set_actor(uuid), core.require_person_merge_actor(uuid), core.person_merge_fingerprint(uuid, uuid, uuid) TO app_runtime;

RESET ROLE;
