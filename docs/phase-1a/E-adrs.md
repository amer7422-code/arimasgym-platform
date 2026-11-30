# E. Architecture Decision Records

All ADRs are **Proposed** until the user approves them at the Phase 1A gate. Format: Context, Decision, Consequences, Alternatives. "Verify" items must be proven by executed tests in Phase 1B; none have been executed yet.

---

### ADR-01 Modular monolith, domain-owned data
- **Context:** 24 domains, small initial team, need for transactional consistency inside a tenant.
- **Decision:** One NestJS deployable, one module per domain, published interfaces, no cross-domain table access.
- **Consequences:** Simple transactions and deployment; discipline needed to prevent coupling (enforced by the dependency check and lint rules).
- **Alternatives:** Microservices (rejected: operational cost, distributed transactions before need).

### ADR-02 Strict acyclic domain dependency graph
- **Decision:** Synchronous calls only downward in layers; events for upward reactions. Graph verified by script in CI.
- **Consequences:** Some flows are eventually consistent (e.g. ledger posting). Accepted.

### ADR-03 Shared database, shared schema, `tenant_id` on every tenant-owned table
- **Decision:** One PostgreSQL 16 database, `tenant_id` on every tenant table, composite foreign keys `(tenant_id, id)` so a row can never reference another tenant's row.
- **Consequences:** Efficient at scale for many small tenants; noisy-neighbour and blast-radius risk (R-03). Enterprise tenants may later get a dedicated database (U-05).
- **Alternatives:** Schema-per-tenant (migration cost grows with tenants), database-per-tenant (cost).

### ADR-04 Row-Level Security as defense in depth, set per transaction
- **Decision:** RLS policies compare `tenant_id` to `current_setting('app.tenant_id')`, set with `set_config(..., true)` (transaction-local) at the start of every Prisma interactive transaction. Application role has no BYPASSRLS and does not own tables; a separate migrator role owns them. Missing setting means zero rows (fail closed).
- **Consequences:** Safe under PgBouncer transaction pooling because nothing is session-scoped. Every data access must run inside such a transaction (wrapper enforced). Prisma cannot declare RLS; it lives in raw SQL migrations.
- **Verify (1B):** behaviour under the pinned Prisma version and under PgBouncer, with executed tests including a negative test (no tenant set returns nothing).

### ADR-05 Prisma as ORM, raw SQL migrations where Prisma cannot express a feature
- **Decision:** Prisma for models and queries; raw SQL for RLS, partial indexes, CHECK and exclusion constraints, triggers, and immutability guards.
- **Consequences:** Two sources of truth risk; mitigate by a migration review checklist and CI check that Prisma schema and database agree.
- **Verify (1B):** `multiSchema` and `prismaSchemaFolder` support in the pinned version before relying on them.

### ADR-06 Money is NUMERIC/Decimal, never floating point
- **Decision:** Database `NUMERIC(p,s)`; application decimal library; currency stored beside every amount; rounding per currency minor unit and a defined rounding mode; no JavaScript `Number` for money.
- **Consequences:** Slightly more code; eliminates a class of defects.

### ADR-07 Double-entry, immutable ledger in D09
- **Decision:** JournalEntry must balance per currency; no UPDATE/DELETE (enforced by trigger and privileges); corrections are reversal entries; closed fiscal periods locked.
- **Consequences:** Reporting is trustworthy; posting rules need care.

### ADR-08 Payment, ProviderPaymentEvent, Invoice and JournalEntry are four different things
- **Decision:** Gateway events are stored verbatim and deduplicated; a Payment is created from a verified event; an Invoice is a bill; the ledger records the effect. Never collapse them.
- **Consequences:** More tables; clear audit and reconciliation.

### ADR-09 SaaS billing separated from tenant finance
- **Decision:** TenantSubscription and PlatformInvoice live in D02 with their own tables and numbering; they never appear in a tenant's ledger or reports.
- **Consequences:** No accidental revenue mix-ups; platform finance can use different currencies and tax rules.

### ADR-10 Transactional outbox, inbox and idempotency in a platform kernel
- **Decision:** Events are written to an outbox in the same transaction as the state change; a relay publishes; consumers dedupe through an inbox; unsafe API calls accept an idempotency key. Delivery is at-least-once.
- **Consequences:** Consumers must be idempotent. The kernel is needed from 1B, earlier than the Master plan (CC-01).

### ADR-11 Canonical naming (Membership, not Subscription)
- **Decision:** See glossary C. `Subscription` is reserved nowhere; `TenantSubscription` is the SaaS term.

### ADR-12 Clinical data isolation (D17)
- **Decision:** Separate database schema, separate database role, field/column encryption for sensitive notes, read-access audit; only `ApprovedExerciseRestriction` crosses to D15; analytics and AI see no clinical data by default.
- **Consequences:** Extra operational work; large reduction in exposure. Legal regime for health data is U-11.

### ADR-13 Dynamic QR via device-bound signed tokens
- **Decision:** Member app holds a private key generated on-device (registered with D01/D06); QR carries a short-lived token signed with it (Ed25519 proposed) plus a counter/time window; the gate or edge validates against the registered public key. Online: server nonce challenge.
- **Consequences:** Works offline; resists casual sharing. **No claim is made that screenshots are impossible to abuse**; short expiry and anti-passback limit the window.
- **Open:** device capabilities (can the reader scan QR at all, what throughput) are [H] X-10.

### ADR-14 AccessEvent, CheckIn and AntiPassbackRecord are distinct
- **Decision:** AccessEvent = raw decision attempt; CheckIn = attendance fact; AntiPassbackRecord = current zone state. One AccessEvent may create zero or one CheckIn.

### ADR-15 Cloud-authoritative edge sync with versioned envelopes
- **Decision:** Cloud is authoritative for entitlements, deny lists and configuration; the edge is authoritative for raw device events it witnessed. Each device has a monotonic sequence; envelopes are versioned and acknowledged; bad envelopes go to quarantine, failed ones to dead-letter.
- **Consequences:** Clear conflict rule. Outage allow/deny behavior is a business decision (U-12).

### ADR-16 Time handling
- **Decision:** `timestamptz` in UTC for instants; IANA timezone per branch; `business_date` computed in branch time at write time for reporting and period assignment.

### ADR-17 Sequence numbering
- **Decision:** Per-tenant, per-series counters in the kernel with a documented gap policy (gapless only where law requires it, else gaps allowed).
- **Open:** whether a target jurisdiction requires gapless invoices (U-08).

### ADR-18 Authorization model
- **Decision:** RBAC with scope (tenant, branch) plus attribute checks for ownership; decisions centralized in D03; permission denial is default.
- **Consequences:** ABAC-style rules may be added later without changing callers.

### ADR-19 API style and contracts
- **Decision:** REST with OpenAPI as source of contract; generated clients for Next.js and Flutter. Events described with JSON Schema. Shared TypeScript types are **not** assumed usable by Flutter; contracts are language-neutral (resolves a Master-prompt contradiction, see G).

### ADR-20 Mobile apps are offline-aware, not offline-first
- **Decision:** Members app caches read data and queues a small set of idempotent actions; staff app likewise. Full offline-first sync is **not** adopted for mobile in 1B–1F. The edge agent is where true offline operation lives.
- **Consequences:** Simpler client; some actions need connectivity. Revisit if reception works from tablets in dead zones (U-13).

### ADR-21 Bilingual master data and RTL support
- **Decision:** Names for catalog-type data stored in both languages; UI strings in catalogs; layouts built RTL-first.

### ADR-22 Observability with tenant context
- **Decision:** Structured logs, metrics and traces carry `tenant_id` and `correlation_id`; PII and clinical content never logged.

### ADR-23 Environments and validation
- **Decision:** Executed validation (tests, migrations, RLS under pooling) requires an environment with package installs and a PostgreSQL 16 instance. The current sandbox has network off (U-10), so Phase 1B must either enable installs or rely on CI.
- **Consequences:** Claims of "verified" are limited to what has actually been run.

### ADR-24 (proposed) D24 Facility and Asset Management as its own domain
- **Decision:** Adopt D24; if rejected, fold into D13 and D23. See U-02.
