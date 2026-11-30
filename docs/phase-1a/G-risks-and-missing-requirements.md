# G. Risk Register, Missing Requirements, Decisions, External Dependencies

## G1. Contradictions and ambiguities found in the source material
| # | Finding | Proposed resolution |
|---|---|---|
| K-1 | Master plan places outbox/inbox in Phase 1D, but 1B–1C domains already emit events | CC-01: move kernel to 1B |
| K-2 | "Offline-first mobile" vs scope and cost; offline operation really matters at gates | ADR-20: mobile offline-aware; edge truly offline |
| K-3 | "Shared TypeScript contracts" vs Flutter clients | ADR-19: language-neutral contracts (OpenAPI, JSON Schema) |
| K-4 | "Franchise" mentioned vs tenant->branch model | U-06 |
| K-5 | User earlier asked for an Admin Dashboard now; Master plan puts UI in Phase 4 | U-09 |
| K-6 | Employee and Resource data needed by Trainers/Classes before their phase | CC-02: pull core records into 1C |
| K-7 | Existing GitHub repo and v3 prototype unreadable/unreviewed | U-01 |
| K-8 | "23 domains" listed; rooms/lockers/equipment have no clear home | D24 proposal, U-02 |

## G2. Risk register
Scale: Likelihood and Impact L/M/H.

| ID | Risk | L | I | Mitigation | Owner phase |
|---|---|---|---|---|---|
| R-01 | RLS context not set on a code path, causing leak or empty results | M | H | Query wrapper only; lint; negative tests; CI | 1B |
| R-02 | PgBouncer transaction pooling breaks tenant context | M | H | Transaction-local setting; executed tests | 1B |
| R-03 | Noisy neighbour in shared DB | M | M | Per-tenant limits, indexes with tenant_id, option for dedicated DB (U-05) | 1F |
| R-04 | Prisma cannot express RLS/constraints; schema drift between Prisma and SQL | H | M | Raw SQL migrations, drift check in CI | 1B |
| R-05 | Float/rounding errors in money | M | H | NUMERIC + decimal lib; tests per currency | 1D |
| R-06 | Ledger mutation or imbalance | L | H | Triggers, privileges, balance constraint | 1D |
| R-07 | Duplicate payments from webhook retries | H | H | Provider event dedupe + idempotency | 1D |
| R-08 | Tax rules wrong for target country | H | H | Resolve U-08 early; accountant review | 1D |
| R-09 | SaaS billing mixed with tenant finance | L | H | Separate tables/roles (ADR-09) | 1C |
| R-10 | Clinical data exposed through analytics/AI/joins | M | H | Separate schema/role/encryption; no default AI access | 1F |
| R-11 | Biometric data legal exposure | M | H | Store on device; legal review (U-11) | 1E |
| R-12 | QR sharing/replay at gates | H | M | Device-bound short-lived token, anti-passback; no absolute claim | 1E |
| R-13 | Hardware assumptions wrong | H | H | Capability declaration; vendor docs before drivers (X-10..15) | 1E |
| R-14 | Edge outage causes lockout or free entry | M | H | Explicit policy per branch (U-12); monitoring | 1F |
| R-15 | Edge clock skew corrupts event ordering | M | M | Sequence numbers + receipt time | 1F |
| R-16 | Event consumers not idempotent | M | M | Inbox pattern; contract tests | 1B |
| R-17 | Scope too large for the team/timeline | H | H | Dose plan, change control, MVP slice (U-14) | all |
| R-18 | Dependency cycles creep in | M | M | CI graph check | all |
| R-19 | Arabic/RTL treated late, costly retrofit | M | M | RTL-first, bilingual fields from 1B | 1B |
| R-20 | Payment gateway unknown or unavailable in region | M | H | Adapter interface; choose by country (X-01) | 1D |
| R-21 | Data retention/deletion obligations unclear | M | M | U-08/U-11; soft-delete + retention class | 1C |
| R-22 | Sandbox cannot install packages or run PostgreSQL, so nothing is "verified" | H | H | Enable installs or CI (U-10); label unverified claims | 1B |
| R-23 | Prototype v3 diverges from new architecture | M | M | Decide U-01: reuse ideas only, no direct port | 1B |
| R-24 | Key management for encryption and device keys undefined | M | H | X-17; decide before 1C | 1C |
| R-25 | Backups and disaster recovery not planned | M | H | Define RPO/RTO (M-26); test restores | 1B |

## G3. Missing requirements (must be answered before or during the stated phase)
| ID | Missing requirement | Needed by |
|---|---|---|
| M-01 | Target countries, currencies and languages for first tenants | 1B |
| M-02 | Expected scale: tenants, branches, members per branch, peak gate events/min | 1B |
| M-03 | Single tenant vs many tenants at launch; who operates the platform | 1B |
| M-04 | Branch-level vs tenant-level membership rights (multi-branch access rules) | 1C |
| M-05 | Role catalog for the first customers | 1C |
| M-06 | Staff onboarding and approval flow | 1C |
| M-07 | Member login method (phone OTP vs email vs both) and OTP provider | 1C |
| M-08 | Membership pricing models (prorating, freeze fees, grace periods) | 1D |
| M-09 | Family/corporate memberships | 1D |
| M-10 | One Person across Lead/Member/Employee: allowed? merge rules? | 1C |
| M-11 | Payment methods needed (cash, card, wallets, bank transfer, installments) | 1D |
| M-12 | Discount, promo, referral and loyalty rules | 1D |
| M-13 | Refund and cancellation policy | 1D |
| M-14 | Lockers, towels, rentals | 1E |
| M-15 | Cash handling and shift reconciliation rules | 1E |
| M-16 | Inventory valuation method (FIFO, weighted average) | 1E |
| M-17 | Batch/expiry tracking needed? | 1E |
| M-18 | Food database source and licensing | 1F |
| M-19 | Which clinical specialties; forms and scoring tools | 1F |
| M-20 | AI use cases and data permissions | post-1F |
| M-21 | Payroll rules per country; salary vs commission mix | 1E |
| M-22 | File/photo storage provider and size limits | 1C |
| M-23 | Notification providers and sender registration (SMS sender IDs, WhatsApp templates) | 1E |
| M-24 | Reporting list: which reports at launch | 1F |
| M-25 | Tenant-facing public API and webhooks | later |
| M-26 | Backup, RPO/RTO, retention periods | 1B |
| M-27 | Accessibility and branding (white-label per tenant?) | 1C |
| M-28 | Member data migration from existing systems | 1D |
| M-29 | Support/ops model: who answers incidents, SLAs | 1B |
| M-30 | Legal documents: terms, privacy policy, waivers per country | 1D |

## G4. Decision register (needs your answer)
| ID | Decision | Recommendation |
|---|---|---|
| U-01 | Prototype v3 / existing repo: discard, reuse ideas only, or port? | Reuse ideas only; rebuild on the new architecture |
| U-02 | Adopt D24 Facility and Asset Management? | Yes |
| U-03 | Move kernel (outbox/inbox/idempotency) into D02 and 1B (CC-01)? | Yes |
| U-04 | Pull Employee and Resource cores forward to 1C (CC-02)? | Yes |
| U-05 | Allow dedicated database for large tenants later? | Design for it, do not build now |
| U-06 | Franchise/tenant groups in scope? | Out of scope for 1B–1F |
| U-07 | Rounding rule: per line or per document? | Per line, document total = sum of lines |
| U-08 | First tenant jurisdiction (tax, e-invoicing, payroll, privacy) | Must be answered; blocks 1D |
| U-09 | Admin dashboard timing: keep in Phase 4, or add a minimal admin UI earlier? | Minimal read-only admin after 1D if you need visibility |
| U-10 | Validation environment: enable package installs/PostgreSQL here, or use CI (GitHub Actions)? | CI with PostgreSQL 16 + PgBouncer service containers |
| U-11 | Health and biometric data legal basis and retention | Counsel input; default to minimum retention |
| U-12 | Edge outage policy per branch: fail open or fail closed? | Fail closed for expired/suspended, allow cached-valid members |
| U-13 | Is reception expected to work with no connectivity? | Assume no; edge covers gates only |
| U-14 | Launch slice: which domains must exist for the first paying tenant? | Memberships, Access, Finance (basic), Reception |

## G5. External integrations needing vendor docs or hardware specs
| ID | Item | Needed for |
|---|---|---|
| X-01 | Payment gateway(s) for target country (API, webhooks, signatures, settlement, refunds) | D08 |
| X-02 | Local wallet / bank transfer / installment providers | D08 |
| X-03 | Card terminal / POS terminal integration (if any) | D10 |
| X-04 | Gateway sandbox and test credentials | D08 |
| X-05 | SMS provider (sender registration, delivery receipts) | D19 |
| X-06 | WhatsApp Business API provider and template approval | D19 |
| X-07 | Push notification (FCM/APNs) setup | D19 |
| X-08 | Receipt printers, barcode scanners, cash drawers | D10 |
| X-09 | Body-composition devices (e.g. InBody): export formats or API | D15 |
| X-10 | Gate/turnstile controller model: protocol, SDK, signals, QR reader capability, throughput | D23, D06 |
| X-11 | Card/RFID reader model and card technology | D06 |
| X-12 | Fingerprint/face device: template handling, on-device matching, SDK, legal constraints | D06 |
| X-13 | Edge host hardware: OS, storage, network, power backup | D22 |
| X-14 | Device offline buffer size and sync behavior | D22 |
| X-15 | Network topology at branches (VLANs, connectivity, outage frequency) | D22 |
| X-16 | Tax authority/e-invoicing system for target country | D08 |
| X-17 | KMS / secret manager and encryption key custody | D02, D17 |
| X-18 | Email provider | D19 |
| X-19 | Maps/geolocation if needed for member app | D01 |
| X-20 | Accounting export formats required by local accountants | D09 |

**Rule:** until an X-item is supplied, the corresponding adapter is specified only as an interface with a declared-capabilities contract; no behavior of real hardware is assumed.
