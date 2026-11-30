# C. Canonical Domain Glossary and Naming Conventions

One term, one meaning, one owner. If two words mean the same thing, one is banned.

## Core terms
| Term | Definition | Owner | Banned synonyms / confusions |
|---|---|---|---|
| Tenant | A customer company on the platform | D02 | "account", "company" (ambiguous) |
| Branch | A physical location of a tenant | D02 | "gym" (ambiguous), "site" |
| TenantSubscription | A tenant's plan with the platform (SaaS billing) | D02 | "Subscription" alone; never used for members |
| PlatformInvoice | Invoice from the platform to a tenant | D02 | "Invoice" alone |
| Membership | A member's purchased right to use a branch/services | D05 | "Subscription" |
| MembershipPlan | The sellable template of a Membership | D05 | "package" (use only for PT/class packs) |
| Member | A person with at least one Membership or lead conversion | D05 | "customer" (use for POS buyers), "client" (use for trainers' clients) |
| Lead | A prospect not yet converted | D04 | "prospect" |
| User | An authenticated principal | D01 | "account" |
| Employee | A person employed by the tenant | D18 | "staff" (informal), "user" |
| Trainer | An Employee (or contractor) with trainer profile | D14 | "coach" in UI only |
| Role / Permission | RBAC grant sets | D03 | "access level" |
| CheckIn | Attendance fact recorded by reception/app/gate flow | D07 | "visit", "entry" |
| AccessEvent | One credential-vs-gate decision attempt (allowed or denied) | D06 | "scan", "swipe" |
| AntiPassbackRecord | Last known zone state per credential for anti-passback | D06 | |
| Credential | QR, card, fingerprint template reference, face reference | D06 | "key" |
| EdgeDevice | The on-premise host running GymBridge-Agent | D23 | "agent" alone, "gateway" |
| GateDevice | Turnstile, door controller or reader | D23 | "terminal" |
| GymBridge-Agent | Software on an EdgeDevice | D22 / D23 | |
| Invoice | Tenant-to-customer bill | D08 | |
| Payment | A tender applied to an Invoice or POS sale | D08 | "transaction" |
| ProviderPaymentEvent | Raw gateway notification, stored verbatim | D08 | "Payment" |
| JournalEntry / JournalLine | Immutable ledger posting | D09 | "transaction" |
| Account | A ledger account in the chart of accounts | D09 | Never means a user account |
| ExchangeRate | Immutable rate with source and effective time | D08 | |
| TaxRate / TaxCode | Rate definition / classification | D08 | |
| Resource | Anything bookable (room, court, trainer slot, equipment) | D24 | "facility" for the domain only |
| ClassSession | One occurrence of a class | D13 | "class" alone |
| Booking | A member's reservation | D13 | "appointment" for clinic only |
| ClinicalRecord | Patient clinical data | D17 | "medical file" |
| ApprovedExerciseRestriction | Minimal clinic-to-coach contract | D17 | Any other clinical field |
| OutboxMessage / InboxMessage | Reliable messaging records | D02 | |
| IdempotencyKey | Client/provider-supplied key for exactly-once effect | D02 | |
| SyncEnvelope | Versioned cloud-edge message | D22 | |

## Naming conventions [P]
- **Domain codes** `D01..D24`. Capability IDs `CAP-Dxx-nn`. Risks `R-nn`, decisions `U-nn`, missing requirements `M-nn`, external dependencies `X-nn`, ADRs `ADR-nn`, change-control `CC-nn`.
- **Database** (for Phase 1B onward, not created yet): tables plural `snake_case`, prefix by domain schema/module; columns `snake_case`; every tenant-owned table has `tenant_id`; primary keys UUID (v7 preferred for index locality); timestamps `*_at` as `timestamptz` UTC; business dates `*_date` as `date` in branch-local time; money `NUMERIC` with explicit currency column; enum values `UPPER_SNAKE`.
- **API**: REST, plural nouns, versioned `/v1`, idempotency header on unsafe financial and booking calls, RFC 7807 problem responses, cursor pagination.
- **Events**: `domain.entity.verb_past` (e.g. `memberships.membership.activated`), versioned `v1`, envelope carries `tenant_id`, `event_id`, `occurred_at`, `causation_id`, `correlation_id`.
- **Code** (later): TypeScript strict, one module per domain, public interface in `index.ts`, no deep imports across domains.
- **Language**: system strings in English keys; Arabic and English values stored together for master data (`name_ar`, `name_en`); user-facing text via i18n catalogs.
- **Money in code**: decimal library only; JavaScript `Number` is forbidden for monetary values.
- **Time in code**: UTC instants everywhere; conversion to branch time only at the edge of the system.
