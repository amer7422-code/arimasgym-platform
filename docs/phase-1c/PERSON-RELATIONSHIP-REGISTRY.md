# Person relationship registry (Phase 1C dose 1C-4)

Status: implemented by migrations 0012 to 0014, **not accepted** (awaiting owner review). Authorisation of 2026-12-01 05:59.
Evidence: see the 1C-4 section of `docs/PROJECT-LOG.md` (LOCAL ONLY until a CI run id is recorded there).

## Why a registry

A merge of two Person rows must never be a blanket "update every foreign key that points at the old person". Each relationship is a
decision: should the row follow the survivor, or keep naming the original person? The registry (`core.person_relationship_registry`)
is where that decision is written down, once, per relationship (`ref_schema.ref_table.ref_column`). The merge function reads the registry
and moves ONLY the rows of REPOINTABLE relationships. Nothing discovers foreign keys at run time.

## Classes

| Class | Meaning | What a merge does | What an unmerge does |
|---|---|---|---|
| `REPOINTABLE` | Operational rows that describe the current relationship with the gym (activity, tasks, notes, bookings that are still open). | Moves the rows of the source Person to the survivor, one ledger row per moved row (`core.person_merge_relationships`). | Moves back exactly the ledger rows, and only if each row still names the survivor. Otherwise REJECTED. |
| `IMMUTABLE_HISTORICAL` | Records of what happened to whom (merge records, consent records, audit references). | Nothing. They keep naming the original Person. | Nothing. |
| `FINANCIAL_SPECIAL` | Money records (invoices, payments, refunds, POS receipts, contract charges). | Nothing. Never rewritten. Reporting that needs a combined view joins through `persons.merged_into`. | Nothing. |
| `CLINICAL_SENSITIVE` | Health and body data (clinical notes, measurements, nutrition plans, injury records). | Nothing. A merge never gives the survivor clinical data of the other Person. | Nothing. |

A registry row needs a handling note of at least ten characters saying why the class was chosen. A REPOINTABLE row is checked by a trigger:
the table must exist, with `tenant_id`, the person column and the primary-key column.

## Consent

Consent records are `IMMUTABLE_HISTORICAL` (seeded). They stay owned by the Person who gave them, through merge and unmerge. A merge creates no
consent record, copies none and infers none. The survivor has consent only for the purposes it recorded itself. Marketing, clinical and photo
purposes stay separate records. New consent needs its own recorded action.

## Rows seeded by the migrations

| Relationship | Class |
|---|---|
| `persons.merged_into` | IMMUTABLE_HISTORICAL |
| `person_merges.survivor_id`, `person_merges.merged_id` | IMMUTABLE_HISTORICAL |
| `consent_records.person_id` | IMMUTABLE_HISTORICAL |
| `person_merge_operations.source_person_id`, `.target_person_id` | IMMUTABLE_HISTORICAL |

No table of the product is REPOINTABLE yet: no operational domain exists. The first one that adds a Person foreign key must add its registry row
in the same migration.

## The schema guard (automatic)

* `core.unregistered_person_references()` lists every foreign key to `core.persons` that has no registry row.
* `core.stale_person_registry_entries()` lists registry rows that no longer match a foreign key.
* `db/tests/49_person_merge.sql` (PM-10b, PM-10c) fails the build when either list is not empty, and PM-10e proves the guard detects a new,
  unclassified foreign key by creating one inside a rolled-back transaction.

**The guard does NOT detect soft references.** A soft reference is a column that holds a person id without a foreign key (a plain uuid column,
a uuid array, or an id inside json). `core.unregistered_person_references()` reads `pg_constraint`; a column that is not part of a foreign key is
invisible to it. Do not read a clean guard as "no Person reference is unprotected".

### Review mechanism for soft references (Phase 1C-4 review remediation, item 5)

Two things work together; neither is a proof, both are enforced in CI (`db/ci/person_review_checks.sh`, step PR-2 and PR-4):

1. **Rule for authors (schema-review convention).** A column that holds a person id needs a foreign key `(tenant_id, person_id)` to `core.persons`
   and a registry row in the same migration. If a soft reference is genuinely unavoidable (for example an append-only audit row), it is
   written into `db/ci/soft-reference-columns.reviewed` as `PERSON_SOFT_REFERENCE` with a registry handling class
   (REPOINTABLE, IMMUTABLE_HISTORICAL, FINANCIAL_SPECIAL or CLINICAL_SENSITIVE) and a reason, and the reviewer of the pull request signs that line off.
2. **Static check.** `db/ci/soft_reference_candidates.sql` lists every column of an application schema that is uuid, uuid[], json or jsonb, or has
   "person" in its name, and is neither part of a primary key nor of any foreign key. CI fails when that list differs from the reviewed file
   (a new unreviewed column, or a reviewed line whose column is gone). PR-4 proves the check fails when a column is added.

Stated limits: a person id stored in a text, integer or bytea column whose name does not contain "person" is not found by the query, and the
content of a json column is not inspected. The check forces a human to look at every new uuid or json column; it cannot know what the column holds.
Today the reviewed list has 11 entries; two are real Person soft references, both in the append-only `audit_log` (`resource_id` when
`resource_type = 'person'`, and `details`), classified IMMUTABLE_HISTORICAL because audit history is never repointed.

**Nothing is built for future domains.** No real REPOINTABLE table exists. The first real domain migration that introduces a Person relationship
must register and classify it (foreign key plus registry row, or a reviewed soft reference) before the table is used.

## Future domains: architecture only, nothing is built

These are the classifications that SHOULD apply when each domain is designed. They are recorded now so that nobody has to guess later. Each domain
still goes through its own authorised phase and its own migration, which must add its registry rows.

| Domain | Typical Person reference | Proposed class |
|---|---|---|
| CRM leads, follow-ups, call notes | lead owner person, contact person | REPOINTABLE (notes and open follow-ups); the lead source and conversion event stay IMMUTABLE_HISTORICAL |
| Members and memberships | member person | REPOINTABLE for the current membership; closed memberships IMMUTABLE_HISTORICAL |
| Contracts and signatures | signer person | IMMUTABLE_HISTORICAL (a signed contract names who signed) |
| Check-ins and attendance | member person | IMMUTABLE_HISTORICAL (who was physically there) |
| POS sales and receipts | customer person | FINANCIAL_SPECIAL |
| Invoices, payments, refunds, credit notes | billed person | FINANCIAL_SPECIAL |
| Training plans and sessions | trainee person | REPOINTABLE for plans still in force; completed sessions IMMUTABLE_HISTORICAL |
| Nutrition plans and food logs | client person | CLINICAL_SENSITIVE |
| Clinical notes, measurements, injuries, health questionnaires | patient person | CLINICAL_SENSITIVE |
| Bookings and class reservations | booked person | REPOINTABLE while the booking is in the future; past bookings IMMUTABLE_HISTORICAL |
| Notifications and message logs | recipient person | IMMUTABLE_HISTORICAL (what was sent to whom); pending queue entries REPOINTABLE |
| Staff profile linked to a person | staff person | IMMUTABLE_HISTORICAL until a separate, authorised workflow exists for staff identity |

When a table mixes classes (for example open and closed bookings), the table is split by a separate column or table. One registry row has one class.

## What is NOT implemented

* The user to Person link (a login belongs to a staff user, not to a Person). **Deferred**, see "Scope reconciliation" in `docs/phase-1b/ACCEPTANCE-GATE.md`.
* The versioned consent-purpose catalogue (purposes are still free text with a format check). **Deferred**, same section.
* The corrective workflow for an unmerge that was REJECTED. A rejected unmerge keeps the evidence (blocked reason, audit row) and changes nothing;
  fixing it needs a separately authorised workflow, and none was built. Financial and clinical history is never rewritten to make an unmerge possible.
* Authentication of the actor: since migration 0017 the actor comes from a signed, one-time, tenant-bound assertion verified in the database
  (`core.assume_actor`; `core.set_actor` no longer exists). The identity issuer that authenticates real people does not exist yet. **F-5 stays
  open**; the exact trust boundary is in `docs/phase-1c/ACTOR-TRUST-BOUNDARY.md`.

## Runtime protection of the registry (proven, not assumed)

The registry changes only through reviewed migrations. This is checked against the real privileges, not against the migration owner:

* ACL: `{app_migrator=arwdDxt/app_migrator, app_runtime=r, platform_admin=r}`; `PUBLIC`, `app_relay` and `app_reporting` hold nothing (PM-14f, PM-14i).
* The five application roles are NOLOGIN, not superuser, not BYPASSRLS, and nobody is a member of the table owner (PM-14j, PM-14k).
* Behavioural denial, inside the SQL suite, for `app_runtime`, `app_relay`, `app_reporting` and `platform_admin`: INSERT, UPDATE, DELETE and TRUNCATE all fail
  with 42501, and the rows are unchanged afterwards (PM-14a..e).
* No SECURITY DEFINER function of schema `core` mentions the registry, so no privileged path exists (PM-14r).
* **Real LOGIN session** (`db/tests/52_registry_runtime_privileges.sh`, RP01..RP05): a throwaway login role that is a member of `app_runtime` only, connected
  directly to PostgreSQL, is refused INSERT, UPDATE, DELETE, TRUNCATE, DISABLE TRIGGER, DROP TRIGGER, ALTER/DROP TABLE, `SET session_replication_role`
  and `SET ROLE` to the owner, `platform_admin`, `app_relay` and the superuser (all 42501); a GRANT it attempts changes nothing; the registry rows and ACL
  are byte-for-byte unchanged. It cannot go through PgBouncer because the pooler's user list only knows `postgres` and `gym_app`; this is stated, not hidden.
* Not claimed: that the migration owner role cannot change the registry (it owns it; that is how migrations work), or that a role created by
  the deployment outside these migrations cannot be granted rights. Production login roles must be members of `app_runtime` only.

## Update 2026-12-02 (1C-5): the MERGE_BLOCKING classification
A fifth classification exists since migration 0018: `MERGE_BLOCKING`. A row classified this way means: while any record of this table names the Person, **no merge or unmerge involving that Person may be proposed, approved, executed or reversed**, and nothing is repointed. For `core.employees` the owner ruling of 2026-12-02 (1C-5b) is: **any employee record (active, on leave, or terminated) blocks automatic Person merge/unmerge.** A terminated historical record blocks as well. The guards report the blockers through `core.person_merge_blockers(tenant, person)`. It is the default answer for a domain that has no merge handler yet (owner decision D-4, 2026-12-02); the first member is `core.employees.person_id`. The registry now holds 9 rows (0 REPOINTABLE, 8 IMMUTABLE_HISTORICAL, 1 MERGE_BLOCKING). Lifting a block needs a dedicated, authorised domain handler; reclassifying the row is not enough. Person merge and unmerge remain NOT PRODUCTION-ENABLED (F-5 application half open). Details: `EMPLOYEE-CORE.md`.
