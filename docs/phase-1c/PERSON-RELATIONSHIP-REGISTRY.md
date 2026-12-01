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

Limit: a soft reference (a plain uuid column with no foreign key) is invisible to the guard. Rule for authors: a column that holds a person id
needs a foreign key `(tenant_id, person_id)` to `core.persons`, so that the guard can see it.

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

* The user to Person link (a login belongs to a staff user, not to a Person).
* The consent-purpose catalogue (purposes are still free text).
* The corrective workflow for an unmerge that was REJECTED. A rejected unmerge keeps the evidence (blocked reason, audit row) and changes nothing;
  fixing it needs a separately authorised workflow.
* An update/delete guard on the registry. Only the migrator role can change it, so a reclassification is a reviewed migration, not a runtime action.
* Authentication of the caller of `core.set_actor`: the database trusts the application to set the actor (gate item F-5 stays open).
