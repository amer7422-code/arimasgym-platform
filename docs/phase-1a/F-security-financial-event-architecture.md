# F. Security and Financial Architecture Decisions

All items **[P] Proposed** unless marked. Nothing here has been implemented or executed.

## F1. Tenant isolation, pool-safe

**Layers (all required):**
1. **Application context.** Every request resolves `tenant_id` (and branch scope) from the authenticated principal, never from client input.
2. **Query wrapper.** All database access goes through one wrapper that opens a transaction and runs `set_config('app.tenant_id', $1, true)` first. Direct client use is forbidden by lint rule.
3. **Schema.** `tenant_id NOT NULL` on every tenant table; composite FK `(tenant_id, id)`; unique constraints include `tenant_id`.
4. **RLS.** `USING` and `WITH CHECK` on `tenant_id = current_setting('app.tenant_id', true)::uuid`. Unset or empty means no rows and no writes.
5. **Roles.** `app_runtime` (no BYPASSRLS, not owner), `app_migrator` (owner, used only in deploy), `app_readonly_reporting` (reads read models), `clinic_runtime` (D17 schema only), `platform_admin` (explicit, audited, separate connection).
6. **Platform-admin access** to cross-tenant data goes through a distinct code path and role; every use is audit-logged.

**Why pool-safe:** the tenant is set with a transaction-local setting, so under PgBouncer transaction pooling nothing leaks to the next client. Session-level `SET` is forbidden.

**Must be proven in 1B (not yet run):** (a) Prisma interactive transactions issue the setting on the same connection as the queries; (b) behaviour behind PgBouncer in transaction mode; (c) a test where tenant A cannot read or write tenant B in every table, and a test where an unset context returns nothing; (d) background jobs set context explicitly.

**Residual risks:** raw queries bypassing the wrapper; superuser misuse; connection-level extension bugs. Mitigated by roles, lint rules, and tests.

## F2. Authentication and session security
- Passwords: memory-hard hash (argon2id preferred, scrypt acceptable); pepper in secret store.
- Access token 5–15 min; refresh token rotating, stored hashed, reuse detection revokes the family.
- MFA for staff and platform admins; rate limits and lockouts per account and per IP; login audit.
- Secrets in a secret manager, never in repo or chat (already a user constraint).
- Webhooks: signature verification with timestamp tolerance and replay protection.

## F3. Financial architecture

### F3.1 Multi-currency
- Each Branch has a **functional currency**; Tenant has a **reporting currency**. Invoices may be in any enabled currency.
- Amounts stored as `(amount NUMERIC, currency CHAR(3))`. Rounding to the currency's minor unit at line level or document level per a documented rule (U-07).
- `ExchangeRate` rows are **immutable** with source, rate, effective instant. A posted document references the exact rate row used. Revaluation is a new journal, never an edit.
- Journal entries balance **per currency** and also carry the functional-currency equivalent; FX gain/loss accounts exist in the default chart.

### F3.2 Multi-tax
- `TaxCode` (classification) and `TaxRate` (value, validity period, jurisdiction); inclusive and exclusive pricing supported per price list.
- Tax computed per line, stored per line (rate id, base, tax amount); totals are sums of stored values, never recomputed on read.
- Jurisdiction rules, e-invoicing and withholding are **unresolved** until the first tenants' country is known (U-08, X-16).

### F3.3 Record separation (ADR-08)
`ProviderPaymentEvent` (raw, deduplicated by provider id) -> `Payment` (verified tender) -> allocated to `Invoice` -> `JournalEntry` (posted by D09 from an event). Each has its own table, owner and immutability rules.

### F3.4 Ledger integrity
- Journal tables: no UPDATE/DELETE privilege for the runtime role; trigger blocks changes; balance check at commit (deferred constraint or trigger).
- Closed fiscal period: inserts rejected.
- Corrections by reversal with `reverses_entry_id`.

### F3.5 SaaS billing separation
D02 holds `TenantSubscription`, `Plan`, `Entitlement`, `PlatformInvoice`, `PlatformPayment`. Separate sequences, separate tax configuration, separate reporting. A tenant cannot read these through tenant APIs except its own plan status. Platform finance operations use `platform_admin` role.

### F3.6 Idempotency and concurrency
- Client idempotency key on payments, refunds, bookings, renewals; stored in kernel with request hash; same key + different payload is an error.
- Money-moving operations use row-level locks or serializable retries; payment captures are recorded exactly once per provider event id.

## F4. Clinical data (D17)
Separate schema and role; column-level encryption with keys per tenant (key management is X-17); read access logged; no joins from other schemas; D15 receives only `ApprovedExerciseRestriction`. Retention and legal basis depend on jurisdiction (U-11).

## F5. Dynamic QR and access security
Device-bound keypair, short-lived signed token, counter or time window, server nonce when online, anti-passback, deny-list sync. Replay inside the validity window is possible if a token is photographed and used first; this is stated, not hidden. Biometric data: store references/templates on device when the hardware supports it; avoid centralizing raw biometrics (X-12, legal U-11).

## F6. Event and Edge contracts

### F6.1 Domain event envelope (v1)
Fields: `event_id` (UUID), `type`, `version`, `tenant_id`, `branch_id?`, `occurred_at` (UTC), `recorded_at`, `correlation_id`, `causation_id`, `actor` (user/device/system), `payload` (schema per type), `payload_hash`. Ordering guaranteed only per aggregate key; consumers dedupe by `event_id`.

### F6.2 Outbox/Inbox
Outbox row written in the business transaction; relay marks sent after publish (at-least-once). Inbox row `(consumer, event_id)` unique; handler runs in the same transaction as its inbox insert.

### F6.3 Edge sync envelope (v1)
Fields: `envelope_id`, `schema_version`, `tenant_id`, `branch_id`, `device_id`, `direction` (CLOUD_TO_EDGE | EDGE_TO_CLOUD), `device_seq` (monotonic per device and direction), `kind`, `created_at`, `payload`, `signature`. Receiver acks highest contiguous sequence; gaps trigger resend; duplicates ignored; unknown major version goes to quarantine; repeated processing failure goes to dead-letter with alert.

### F6.4 Edge conflict rules
- Cloud wins for entitlements, deny lists, rules, configuration.
- Edge wins for raw events it observed (AccessEvent, heartbeat) and they are appended, never merged.
- Clock skew: edge timestamps recorded with receipt time; skew beyond threshold flagged.
- **Outage mode (allow vs deny) is a business decision** (U-12); it must be explicit per branch and logged.

### F6.5 What is not assumed
No assumption about gate/reader protocols, SDKs, biometric capability, offline storage size, QR scan support, or event rates. These come from vendor documents and hardware specifications (G, X-10 to X-15). The edge contract above is transport-level and device-agnostic; device drivers are separate adapters to be specified after hardware is chosen.

## F7. Privacy and compliance (principles only)
Consent records, data export and erasure workflows, minimization of PII in logs, regional rules unknown (U-08, U-11). No legal conclusions drawn here; local counsel input required.
