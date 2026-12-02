# Phase 1C-7 Requirements Preparation (documentation only)

> **Update 2026-12-02 23:58: 1C-7 was accepted as built by the owner ("نعم قبول", 23:56). The M-22 values below were not individually confirmed and the other open decisions were not answered; see `docs/PROJECT-LOG.md`.**
> **Status 2026-12-02 (updated 22:15):** this document was written first as documentation only; 1C-7 was then built on the owner instruction of 21:15 with the M-22 values below as PROVISIONAL (migration 0021, see docs/PROJECT-LOG.md). The text of this document is otherwise unchanged and still describes the earlier documentation-only state: Not an authorisation of 1C-7. No migration, SQL, test, Prisma model or code is written or implied. 1C-6 stays pending (D-6, D-16, D-17, D-18, 17a, X/Z/W open; 0021 not authorised). Every recommendation below is mine, not a decision, until the owner answers it in writing.
> Source of scope: `docs/phase-1a/H-phase-1b-1f-execution-plan.md` row 1C-7 ("FileObject metadata, tenant-scoped access"; exit evidence "access tests"), the ownership matrix (`FileObject metadata`: D02 proposed, owners reference, PII, M-22) and M-22 in `docs/phase-1c/PHASE-1C-REQUIREMENTS-PREP.md`.

## 1. Scope of 1C-7 as the approved plan states it

| In scope (plan wording) | Not in scope |
|---|---|
| metadata of stored files, under RLS, tenant-scoped | the object store itself, uploads, downloads, signed URL issuing (application layer, Phase 2) |
| tenant-scoped access rules, proven by access tests | clinical attachments and consent documents (Phase 1E clinical boundary) |
| | virus scanning, image processing, CDN |
| | any module that consumes files (member photo D04, employee documents D18, progress photos) |

The database can only hold metadata. It cannot see the object store, so it cannot prove an object exists, matches its checksum, or was deleted. That duty is the application's (see section 5).

## 2. Decisions needed before 1C-7 starts (M-22 split into parts)

Numbering M-22a to M-22h avoids the existing F-n follow-up numbers. Each row: question, what it blocks, my recommendation (not a decision), what I need.

| ID | Question | Blocks | Recommendation (mine) | I need from you |
|---|---|---|---|---|
| M-22a | Storage provider and region | the key format, the signed-URL design, the data-residency statement | an S3-compatible interface so the provider can change; I have not compared prices or regions and will not choose without your constraints | provider preference or constraints: budget, country, data residency |
| M-22b | Size limits and type allowlist per file kind | CHECK constraints on metadata | starting point: photos 5 MB, documents 10 MB; allowlist by MIME type and extension, both recorded | confirm or change the numbers and the allowed types |
| M-22c | Which file kinds exist in 1C-7 | the `kind` enum | PHOTO and DOCUMENT only; clinical attachments excluded until the 1E clinical boundary exists | confirm the kinds, or add others |
| M-22d | How files are linked to their owners | whether 1C-7 needs link tables | the file row stays in D02; each consuming domain owns its own link row (member photo, employee document) so deleting a person-side record cannot silently orphan a file; no polymorphic `owner_type/owner_id` column | approve the link-table approach or choose polymorphic |
| M-22e | File lifecycle and states | the state machine | PENDING (metadata written, upload not confirmed) -> AVAILABLE (application confirmed object and checksum) -> DELETED (soft); no hard delete of metadata; AVAILABLE rows frozen except the state change | confirm states, retention period and legal-hold handling |
| M-22f | Signed URL time-to-live and who issues it | application design, access audit | issued by the application after a permission check, short-lived, never stored in the database; TTL is a policy value set outside the schema | confirm the TTL range or leave it as a policy to set in Phase 2 |
| M-22g | Per-tenant storage quota | link to D02 entitlements | reuse `core.entitlement_limit` for a storage-bytes limit; metadata keeps the size, the application enforces on upload | confirm that quota is enforced, and whether over-quota blocks or only warns |
| M-22h | Who may read a file | the permission codes | a read check on the owning record's permission plus tenant scope; no new broad "read any file" code; whether to add a `file.*` code is your call, as with D-17 for `resource.hold.release` | decide whether a dedicated permission code exists |

## 3. Constraints taken from existing decisions

- Tenant isolation: FORCE RLS on the metadata table, `tenant_id` in the key prefix, and a CHECK that the object key starts with the tenant id, so a row cannot point at another tenant's prefix. Tested against cross-tenant reads and writes.
- Roles: `app_runtime` reads and inserts under RLS; finalising a file (PENDING -> AVAILABLE) needs the checksum the application verified; `app_migrator` owns the table; no tenant-visible role may rewrite checksum or size once AVAILABLE.
- Master prompt 11: classify the data (PII, and sensitive personal for progress photos), protect medical attachments separately, short-lived signed URLs, audit of access. Clinical files stay out of 1C-7.
- F-5 (trusted actor): the database cannot authenticate who is reading. Audit of file access is the application's duty until the issuer exists, exactly as for roles and Person merge. 1C-7 must not claim otherwise.
- Person merge: `core.employees` is MERGE_BLOCKING; the same question applies to files linked to a Person. A merge or unmerge must not strand a file link. This is a test case, not a new rule.
- PG-05 / R-04: every new table adds RLS policies and constraints Prisma cannot model; the unmodelled-object list and the inventory must grow with it. Nothing here changes that process.

## 4. Risks and open points

| ID | Risk | Note |
|---|---|---|
| FR-1 | Metadata says AVAILABLE but the object is gone or differs | no database check is possible; needs an application reconciliation job (Phase 2) and a way to mark a row QUARANTINED; not a 1C-7 test |
| FR-2 | Orphan objects after a failed upload | PENDING rows older than a window need cleanup by the application |
| FR-3 | Member-facing photos are sensitive personal data | privacy controls (who sees progress photos) belong to Phase 3; 1C-7 stores kind and owner only |
| FR-4 | Deletion and retention | right-to-erasure and legal hold are policy decisions (M-22e); jurisdiction not assessed (U-08 still open) |
| FR-5 | Signed URL leakage | a URL works for anyone holding it until it expires; TTL and single-use are application choices; the database cannot help |
| FR-6 | Content type is client-claimed | MIME and extension must be checked by the application against the allowlist; the database stores both, trusts neither |
| FR-7 | The 11-code permission catalogue is a baseline | adding a `file.*` code touches 1C-2 data and the ceiling; amendment rules apply |

## 5. What the database will and will not prove (if 1C-7 is authorised)

Will prove, by named access tests: cross-tenant read and write denied; key prefix equals tenant; size and kind CHECKs; state transitions allowed and denied; frozen fields after AVAILABLE; soft delete only; runtime cannot touch another tenant's rows under pooled connections; quota function behaviour if M-22g is chosen.

Will not prove: that an object exists, that a checksum matches, that a signed URL expires, that the caller is who they claim (F-5). These stay documented limits, not claims.

## 6. Order I propose (a recommendation, not an instruction)

1. Close the 1C-6 decisions first, or park 1C-6 explicitly (D-16, D-17, D-18, 17a, X/Z/W, D-6 with the production host named).
2. Owner answers M-22a to M-22h, or says "use your recommendation" per item; I record each with its date.
3. A short pre-execution plan for 1C-7 (artefacts, tests, CI evidence), reviewed before any new authorisation.
4. Only then an explicit "start 1C-7 only".

## 7. Unchanged

Migrations 0001 to 0020 byte-for-byte; no 0021; no tests, SQL, Prisma schema or code; no 1C-8. Open: PG-06, PG-07 (F-1 to F-3), R-02, R-04, R-05, F-4, F-5 (application half). Person merge/unmerge NOT PRODUCTION-ENABLED. Status line "PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING". Not approved as final: this document, the 1C-6 register and the classification.
