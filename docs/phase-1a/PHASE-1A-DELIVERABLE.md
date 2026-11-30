# Phase 1A: Product Discovery and Architectural Foundation

Project: arimasgym.com gym/fitness/sports/retail/rehab SaaS platform.

| File | Deliverable |
|---|---|
| `A-capability-matrix.md` | A. Product requirements and capability matrix |
| `B-domain-architecture.md` | B. 23-domain architecture and dependency map (+ proposed D24) |
| `C-glossary.md` | C. Canonical glossary and naming conventions |
| `D-data-ownership-matrix.md` | D. Initial domain data ownership matrix |
| `E-adrs.md` | E. Architecture decision records |
| `F-security-financial-event-architecture.md` | F. Security, financial, event and edge decisions |
| `G-risks-and-missing-requirements.md` | G. Risks, missing requirements, decisions, external dependencies |
| `H-phase-1b-1f-execution-plan.md` | H. Doses for Phases 1B–1F |
| `I-phase-1a-acceptance-checklist.md` | I. Acceptance checklist |
| `tools/check_domain_graph.py` | The only executed check: DAG acyclicity and domain coverage |

Tags: **[C]** confirmed, **[P]** proposed, **[U]** unresolved, **[H]** needs hardware/vendor documents.

This phase contains no Prisma schema and no application code. Phase 1B does not start without explicit authorization.
# A. Product Requirements and Capability Matrix

**Status legend** (used in every Phase 1A document)

| Tag | Meaning |
|---|---|
| **[C]** Confirmed | Stated in the Master System Prompt or by the user in this conversation |
| **[P]** Proposed | My recommendation; not yet approved |
| **[U]** Unresolved | A decision or fact is missing; see G (U-xx, M-xx) |
| **[H]** Hardware/vendor-dependent | Cannot be specified until vendor docs or hardware specs exist; see G (X-xx) |

**Phase column** = first phase in which the capability gets *data-model* support (not UI). Phases follow the Master plan: 1B foundation, 1C identity/tenancy/people, 1D commercial core, 1E operations, 1F clinical/edge/analytics.

**Scope note.** Capabilities below are *requirements to design for*. Nothing here is built. No schema or code exists yet.

---

## Product scope [C]

Enterprise multi-tenant SaaS for fitness, gym, sports, retail and rehabilitation businesses. Backend NestJS + Prisma + PostgreSQL 16. Web admin Next.js. Mobile Flutter (members app, staff app). On-premise **GymBridge-Agent** for gates and devices. Arabic (RTL) and English (LTR).

## Tenancy model
- [C] Many tenants (companies); each tenant has branches.
- [P] Franchise hierarchy (tenant groups) is **not** modelled in 1B–1F unless U-06 says otherwise.

---

## D01 Identity and Authentication
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D01-01 | User accounts (staff, member, platform admin) with separate principal types | [C] | 1C |
| CAP-D01-02 | Password login with a memory-hard hash (scrypt or argon2id) | [P] | 1C |
| CAP-D01-03 | Short-lived access tokens + rotating refresh tokens, revocable sessions | [P] | 1C |
| CAP-D01-04 | OTP login by phone (SMS/WhatsApp) for members | [U] M-07 | 1C |
| CAP-D01-05 | MFA for staff and platform admins | [P] | 1C |
| CAP-D01-06 | Device registration for mobile (needed for dynamic QR key binding) | [P] | 1C |
| CAP-D01-07 | Login audit, lockout, rate limiting | [P] | 1C |

## D02 Tenant and Branch Management (+ Platform Kernel, Platform Billing)
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D02-01 | Tenant, Branch, Branch settings (timezone, currency, tax, language, opening hours) | [C] | 1B |
| CAP-D02-02 | Platform kernel: outbox, inbox, idempotency keys, audit log, domain event registry | [P] CC-01 | 1B |
| CAP-D02-03 | TenantSubscription, plan, entitlements, feature flags (SaaS billing) | [C] | 1C |
| CAP-D02-04 | PlatformInvoice and platform payments, **separate** from tenant finance | [C] | 1C |
| CAP-D02-05 | Tenant lifecycle (trial, active, suspended, closed), data export and deletion policy | [P] | 1C |
| CAP-D02-06 | Per-tenant sequence generators (invoice numbers, member numbers) with gap policy | [P] | 1B |

## D03 RBAC and Permissions
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D03-01 | Roles, permissions, role-to-permission mapping, per tenant and per branch scope | [C] | 1C |
| CAP-D03-02 | Permission checks by action + resource + scope, deny by default | [P] | 1C |
| CAP-D03-03 | Discount/refund/override limits by role (carried from prototype v3) | [P] | 1D |
| CAP-D03-04 | Approval workflows (maker-checker) for sensitive actions | [P] | 1D |
| CAP-D03-05 | Clinical-data access tier (separate from general staff roles) | [C] | 1F |

## D04 CRM and Leads
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D04-01 | Lead capture, source tracking, pipeline stages | [C] | 1D |
| CAP-D04-02 | Lead to member conversion | [C] | 1D |
| CAP-D04-03 | Follow-up tasks and reminders for sales staff | [P] | 1D |
| CAP-D04-04 | Referral / promo code tracking | [U] M-12 | 1D |
| CAP-D04-05 | Marketing consent records (per channel) | [P] | 1D |

## D05 Memberships
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D05-01 | Member profile (person, contact, emergency contact, photo) | [C] | 1D |
| CAP-D05-02 | Membership plans (duration, visit-limited, class-pack, PT-pack, multi-branch rights) | [C] | 1D |
| CAP-D05-03 | Membership instance lifecycle: pending, active, frozen, expired, cancelled | [C] | 1D |
| CAP-D05-04 | Freeze, transfer, upgrade/downgrade, renewal (idempotent) | [C] | 1D |
| CAP-D05-05 | Family / corporate group memberships | [U] M-09 | 1D |
| CAP-D05-06 | Waivers and consent capture | [P] | 1D |
| CAP-D05-07 | Entitlement query interface used by Access, Classes, POS | [P] | 1D |

## D06 Access Control
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D06-01 | Access decision: is this credential allowed through this gate now | [C] | 1E |
| CAP-D06-02 | Credentials: dynamic QR, card, fingerprint, face, manual | [C] / [H] per device | 1E |
| CAP-D06-03 | AccessEvent record (every attempt, allowed or denied, with reason) | [C] | 1E |
| CAP-D06-04 | Anti-passback (AntiPassbackRecord) with zone model | [C] | 1E |
| CAP-D06-05 | Offline access decision cache for edge (entitlement snapshot) | [P] | 1F |
| CAP-D06-06 | Blacklist / suspended-member deny list | [P] | 1E |
| CAP-D06-07 | Dynamic QR: device-bound signed token, short expiry | [P] (no screenshot-proof claim) | 1E |

## D07 Reception
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D07-01 | CheckIn (staff-visible attendance event, distinct from AccessEvent) | [C] | 1E |
| CAP-D07-02 | Front-desk member lookup and quick actions | [C] | 1E |
| CAP-D07-03 | Visitor / day-pass / guest handling | [P] | 1E |
| CAP-D07-04 | Lockers and towels | [U] M-14 | 1E |
| CAP-D07-05 | Shift open/close and cash drawer reconciliation hook | [P] | 1E |

## D08 Financial Management
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D08-01 | Invoice, invoice lines, credit notes | [C] | 1D |
| CAP-D08-02 | Payment (tender) and ProviderPaymentEvent (raw gateway events) as separate records | [C] | 1D |
| CAP-D08-03 | Multi-currency amounts with per-currency rounding, immutable exchange rates | [C] | 1D |
| CAP-D08-04 | Multi-tax (rates, inclusive/exclusive, per-line, per-jurisdiction) | [C] | 1D |
| CAP-D08-05 | Refunds, partial refunds, chargebacks | [P] | 1D |
| CAP-D08-06 | Installment plans and recurring billing | [C] | 1D |
| CAP-D08-07 | Payment gateway adapters | [H] X-01..X-04 | 1D |
| CAP-D08-08 | E-invoicing / tax authority reporting | [U] U-08 | 1D |
| CAP-D08-09 | Idempotent payment and webhook handling | [P] | 1D |

## D09 Accounting Ledger
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D09-01 | Chart of accounts per tenant | [C] | 1D |
| CAP-D09-02 | Double-entry journal; entries immutable and balanced; reversal-only corrections | [C] | 1D |
| CAP-D09-03 | Fiscal periods and period close/lock | [P] | 1D |
| CAP-D09-04 | Posting rules: domain event to journal entry | [P] | 1D |
| CAP-D09-05 | Trial balance and basic statements data | [P] | 1F |

## D10 POS
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D10-01 | Retail and café sales: cart, line items, discounts, tenders | [C] | 1E |
| CAP-D10-02 | Product catalog and price lists per branch | [C] | 1E |
| CAP-D10-03 | Register sessions, cash in/out, Z-report | [P] | 1E |
| CAP-D10-04 | Returns and exchanges | [P] | 1E |
| CAP-D10-05 | Receipt printer and barcode scanner integration | [H] X-08 | 1E |

## D11 Inventory
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D11-01 | Items, SKUs, units of measure, variants | [C] | 1E |
| CAP-D11-02 | Stock ledger (movements, never overwritten), valuation method | [C] / [U] M-16 | 1E |
| CAP-D11-03 | Warehouses and branch stock locations, transfers | [P] | 1E |
| CAP-D11-04 | Stock counts and adjustments with reason codes | [P] | 1E |
| CAP-D11-05 | Batch/expiry tracking (supplements, food) | [U] M-17 | 1E |

## D12 Procurement
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D12-01 | Suppliers, purchase orders, goods receipts | [C] | 1E |
| CAP-D12-02 | Supplier invoices and three-way match | [P] | 1E |
| CAP-D12-03 | Reorder points and suggested orders | [P] | 1E |

## D13 Classes and Bookings
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D13-01 | Class definitions, schedules, recurrence, rooms | [C] | 1E |
| CAP-D13-02 | Booking, waitlist, cancellation windows, late-cancel penalties | [C] | 1E |
| CAP-D13-03 | Capacity and resource conflict checks (room, trainer) | [C] | 1E |
| CAP-D13-04 | PT session booking | [C] | 1E |
| CAP-D13-05 | Attendance marking tied to CheckIn | [P] | 1E |
| CAP-D13-06 | Online booking from members app | [C] | 1E |

## D14 Trainer Management
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D14-01 | Trainer profile, certifications, specialties | [C] | 1C (core) |
| CAP-D14-02 | Availability and schedules | [C] | 1E |
| CAP-D14-03 | Client assignment and trainer-member relationships | [C] | 1E |
| CAP-D14-04 | Commission rules and earnings statements | [P] | 1E |
| CAP-D14-05 | Substitute and cover handling | [P] | 1E |

## D15 Fitness and Workouts
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D15-01 | Exercise library (bilingual) | [C] | 1F |
| CAP-D15-02 | Workout programs and assignments | [C] | 1F |
| CAP-D15-03 | Workout logs and progress tracking | [C] | 1F |
| CAP-D15-04 | Body measurements / InBody-type results | [C] / [H] X-09 | 1F |
| CAP-D15-05 | Respect of ApprovedExerciseRestriction from clinic | [C] | 1F |

## D16 Nutrition
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D16-01 | Meal plans and templates | [C] | 1F |
| CAP-D16-02 | Food database (bilingual) | [U] M-18 | 1F |
| CAP-D16-03 | Member nutrition goals and logs | [C] | 1F |
| CAP-D16-04 | Dietitian consults | [P] | 1F |

## D17 Rehabilitation Clinic
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D17-01 | Clinical patient record, separate schema, role and encryption | [C] | 1F |
| CAP-D17-02 | Assessments, treatment plans, sessions, progress notes | [C] | 1F |
| CAP-D17-03 | Clinician scheduling (reuses D13 resources) | [P] | 1F |
| CAP-D17-04 | ApprovedExerciseRestriction: minimal contract exposed to coaches | [C] | 1F |
| CAP-D17-05 | Clinical audit trail (read access logged) | [P] | 1F |
| CAP-D17-06 | Clinical data retention and legal-hold rules | [U] U-11 | 1F |

## D18 HR and Payroll
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D18-01 | Employee record, contracts, positions, branch assignment | [C] | 1C (core) |
| CAP-D18-02 | Attendance, shifts, leave | [C] | 1E |
| CAP-D18-03 | Payroll runs, components, deductions, payslips | [C] | 1E |
| CAP-D18-04 | Statutory payroll rules (social insurance, tax) | [U] U-08 | 1E |
| CAP-D18-05 | Posting of payroll to ledger | [P] | 1E |

## D19 Notifications and Automation
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D19-01 | Templates (AR/EN), channels: push, SMS, WhatsApp, email, in-app | [C] | 1E |
| CAP-D19-02 | Delivery log and retries | [P] | 1E |
| CAP-D19-03 | Rule-based automation (expiry reminders, birthday, inactivity) | [C] | 1E |
| CAP-D19-04 | Provider adapters (SMS, WhatsApp, push) | [H] X-05..X-07 | 1E |
| CAP-D19-05 | Opt-in/out and quiet hours | [P] | 1E |

## D20 Analytics and Reporting
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D20-01 | Operational dashboards (members, revenue, attendance) | [C] | 1F (data) |
| CAP-D20-02 | Read models and materialized views fed by events | [P] | 1F |
| CAP-D20-03 | Scheduled and exportable reports | [C] | 1F |
| CAP-D20-04 | Admin dashboard (Bento Grid) UI | [C] request / deferred U-09 | Phase 4 |

## D21 AI Services
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D21-01 | Churn risk, recommendations, assistant features | [C] (named) / scope [U] M-20 | post-1F |
| CAP-D21-02 | Model/provider abstraction, prompt and output logging, PII redaction | [P] | post-1F |
| CAP-D21-03 | No AI access to clinical data without explicit policy | [P] | post-1F |

## D22 Edge Synchronization
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D22-01 | Versioned sync envelopes cloud<->edge | [C] | 1F |
| CAP-D22-02 | Per-device sequence numbers, acknowledgements, resume | [P] | 1F |
| CAP-D22-03 | Conflict policy (cloud-authoritative for entitlements, edge-authoritative for raw device events) | [P] | 1F |
| CAP-D22-04 | Quarantine and dead-letter handling | [P] | 1F |
| CAP-D22-05 | Edge outage behaviour (allow/deny policy per branch) | [U] U-12 | 1F |

## D23 Device Management
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D23-01 | Device registry: EdgeDevice (agent host), GateDevice (turnstile/reader) | [C] | 1E |
| CAP-D23-02 | Device enrolment, certificates/keys, rotation | [P] | 1E |
| CAP-D23-03 | Heartbeats, health, firmware version | [P] | 1E |
| CAP-D23-04 | Capability declaration per device model (never assumed) | [P] | 1E |
| CAP-D23-05 | Hardware vendor specifics | [H] X-10..X-15 | 1E |

## D24 Facility and Asset Management (PROPOSED)
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-D24-01 | Rooms, zones, courts, pools, lockers as bookable Resources | [P] CC-02 | 1C (core) |
| CAP-D24-02 | Equipment register, maintenance schedules | [P] | 1E |
| CAP-D24-03 | Facility closures and blackout dates | [P] | 1E |

---

## Cross-cutting capabilities
| ID | Capability | Status | Phase |
|---|---|---|---|
| CAP-X-01 | Arabic RTL / English LTR; bilingual master data; locale-aware numerals and dates | [C] | all |
| CAP-X-02 | UTC timestamptz storage, IANA timezone per branch, branch-local business date | [P] | 1B |
| CAP-X-03 | Immutable audit log for security and financial events | [P] | 1B |
| CAP-X-04 | Soft delete and retention policy per entity class | [P] | 1B |
| CAP-X-05 | File storage (photos, documents) with tenant-scoped access | [P] M-22 | 1C |
| CAP-X-06 | Data privacy: consent, export, erasure workflows | [P] U-08 | 1C |
| CAP-X-07 | Observability: structured logs, metrics, tracing with tenant context | [P] | 1B |
| CAP-X-08 | Public API versioning and webhooks for tenants | [U] M-25 | later |

## Counts
24 domains (23 confirmed + D24 proposed). 133 capability rows above (counted by script, including 8 cross-cutting) are a *superset*; items tagged [U] or [H] are not yet buildable as specified.
# B. 23-Domain Architecture and Dependency Map

**Result of the executed check:** 24 domains (D01–D23 confirmed, D24 proposed), 75 synchronous edges, **acyclic**, 7 layers. Command and output: `tools/check_domain_graph.py --graph-only`, saved in `tools/graph-check-output.txt`.

## Architectural style [P]
- **Modular monolith** (one deployable backend), domains as modules with published interfaces. Split into services later only on evidence (scaling, team boundaries).
- A domain **owns its tables**. No other domain reads or writes them directly. Cross-domain access goes through (a) the owner's published interface (synchronous) or (b) domain events (asynchronous).
- **Synchronous dependency** = calling another domain's interface. These form the DAG below and must stay acyclic. **Event subscriptions are not edges**; they let lower-layer domains react to higher-layer facts without a reverse dependency.
- Contract-first: every published interface and event has a versioned schema before implementation.

## Domain list

| Code | Domain | Status |
|---|---|---|
| D01 | Identity and Authentication | [C] |
| D02 | Tenant and Branch Management (+ Platform Kernel, Platform Billing) | [C] with kernel placement [P] CC-01 |
| D03 | RBAC and Permissions | [C] |
| D04 | CRM and Leads | [C] |
| D05 | Memberships | [C] |
| D06 | Access Control | [C] |
| D07 | Reception | [C] |
| D08 | Financial Management | [C] |
| D09 | Accounting Ledger | [C] |
| D10 | POS | [C] |
| D11 | Inventory | [C] |
| D12 | Procurement | [C] |
| D13 | Classes and Bookings | [C] |
| D14 | Trainer Management | [C] |
| D15 | Fitness and Workouts | [C] |
| D16 | Nutrition | [C] |
| D17 | Rehabilitation Clinic | [C] |
| D18 | HR and Payroll | [C] |
| D19 | Notifications and Automation | [C] |
| D20 | Analytics and Reporting | [C] |
| D21 | AI Services | [C] |
| D22 | Edge Synchronization | [C] |
| D23 | Device Management | [C] |
| D24 | Facility and Asset Management | [P] (proposed, U-02) |

D24 exists because rooms, courts and lockers are needed by D13 and D07 but fit neither Classes nor Inventory. If rejected, its capabilities fold into D13 and D23 and the graph stays acyclic (D24 is a leaf-ish layer-1 node).

## Layers (from the executed check)

| Layer | Domains | Meaning |
|---|---|---|
| 0 | D02 | Root: tenant, branch, kernel |
| 1 | D01, D09, D23, D24 | Identity, ledger, devices, facilities |
| 2 | D03, D19 | Permissions, notifications |
| 3 | D05, D11, D18, D20 | Memberships, inventory, HR, analytics |
| 4 | D04, D06, D12, D14, D21 | CRM, access, procurement, trainers, AI |
| 5 | D08, D13, D15, D16, D22 | Finance, classes, workouts, nutrition, edge sync |
| 6 | D07, D10, D17 | Reception, POS, clinic |

Rule: a domain may depend only on domains in a **lower** layer. A proposed new edge that points upward or sideways fails review and the check script.

## Synchronous dependency table (source of truth is the script)

| Domain | Depends on (sync) |
|---|---|
| D02 | none |
| D01 | D02 |
| D03 | D02, D01 |
| D09 | D02 |
| D23 | D02 |
| D24 | D02 |
| D05 | D02, D01, D03 |
| D04 | D02, D01, D03, D05 |
| D11 | D02, D03, D09 |
| D08 | D02, D03, D09, D05, D04 |
| D10 | D02, D03, D08, D11 |
| D12 | D02, D03, D11 |
| D18 | D02, D01, D03, D09 |
| D14 | D02, D03, D18, D05 |
| D13 | D02, D03, D05, D24, D14 |
| D15 | D02, D03, D05, D14 |
| D16 | D02, D03, D05, D14 |
| D17 | D02, D03, D05, D13, D18 |
| D06 | D02, D03, D05, D23 |
| D07 | D02, D03, D05, D06, D13, D08, D24 |
| D22 | D02, D23, D06 |
| D19 | D02, D01 |
| D20 | D02, D03 |
| D21 | D02, D03, D20 |

D19, D20 and D21 receive their information through **events and read models**, not by calling business domains. That is why they sit low in the graph despite touching everything.

## Key event flows (asynchronous, not edges) [P]
| Event (owner) | Consumers | Purpose |
|---|---|---|
| MembershipActivated / Expired / Frozen (D05) | D06, D19, D20, D22 | Access snapshot, reminders, edge sync |
| InvoiceIssued, PaymentCaptured, RefundIssued (D08) | D09, D05, D19, D20 | Ledger posting, membership activation |
| StockMoved (D11) | D09, D20 | Inventory valuation postings |
| PosSaleCompleted (D10) | D08, D11, D20 | Invoice, stock decrement |
| BookingConfirmed / Cancelled (D13) | D05, D19, D14, D20 | Pack usage, reminders, trainer calendar |
| AccessEventRecorded (D06) | D07, D20, D19 | Attendance, analytics, alerts |
| ApprovedRestrictionChanged (D17) | D15 | Coach-visible restriction |
| PayrollRunPosted (D18) | D09 | Ledger |
| DeviceHeartbeatLost (D23) | D19, D22 | Alerts, outage mode |

## Ownership boundary rules
1. Money movement is owned by D08; money **recording** by D09. Nobody else writes journal entries.
2. D05 owns "is this member entitled"; D06 only asks.
3. D17 data never leaves D17 except the minimal `ApprovedExerciseRestriction` contract.
4. D22 never owns business data; it transports envelopes for domains that do.
5. D02 owns tenancy and the kernel; domains must not implement their own outbox or idempotency tables.
6. Reporting (D20) reads read models only, never a domain's tables.

## Mobile and web consumers (not domains)
Members app (Flutter), staff app (Flutter), web admin (Next.js), and GymBridge-Agent are **clients** of published APIs. They own no business rules.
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
# D. Initial Domain Data Ownership Matrix

Entity **groups** only (not tables; no schema yet). "Owner" is the only domain allowed to write. "Readers" read through the owner's interface, an event, or a read model, never a direct table join.

Columns: Group | Owner | Readers | Sensitivity | Notes. Sensitivity: **PII**, **FIN** (financial), **CLIN** (clinical), **SEC** (security), **OPS** (operational).

## Platform and identity
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Tenant, Branch, BranchSettings | D02 | all | OPS | tenant_id root |
| Outbox, Inbox, IdempotencyKey, SequenceCounter, DomainEventRegistry | D02 | kernel only | OPS | kernel, not business data |
| AuditLog (security and financial) | D02 | D03 (admin read), D20 | SEC | append-only |
| TenantSubscription, Plan, Entitlement, FeatureFlag | D02 | all (entitlement check) | FIN | SaaS side |
| PlatformInvoice, PlatformPayment | D02 | platform admins | FIN | never mixed with D08 |
| User, Credential-of-login (password hash), Session, RefreshToken, MFA | D01 | D03 | SEC | |
| MobileDevice (app install, key binding) | D01 | D06 | SEC | for dynamic QR |
| Role, Permission, RoleAssignment, ApprovalPolicy | D03 | all (check) | SEC | |
| FileObject metadata | D02 [P] | owners reference | PII | M-22 |

## People and sales
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Person (shared identity record: name, contact) | D05 [P] | D04, D14, D18 via interface | PII | one person, many roles (M-10) |
| Lead, LeadActivity, Pipeline | D04 | D20 | PII | |
| MarketingConsent | D04 | D19 | PII | |
| Member, MemberProfile, EmergencyContact, Waiver | D05 | D06, D07, D13 | PII | |
| MembershipPlan, Membership, MembershipFreeze, MembershipTransfer | D05 | D06, D08, D13, D20 | FIN/OPS | |
| EntitlementSnapshot (derived) | D05 | D06, D22 | SEC | feeds edge |
| Employee, Contract, Position | D18 | D14, D03 | PII/FIN | |
| Shift, AttendanceRecord, LeaveRequest | D18 | D14, D20 | PII | |
| PayrollRun, PayrollLine, Payslip | D18 | D09 (event) | FIN/PII | |
| TrainerProfile, Certification, Availability, ClientAssignment | D14 | D13, D15, D16 | PII | |
| CommissionRule, CommissionStatement | D14 | D18, D09 (event) | FIN | |

## Operations and access
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Resource (room, court, locker, zone), Equipment, Closure | D24 | D13, D07 | OPS | proposed domain |
| ClassDefinition, ClassSession, Booking, Waitlist | D13 | D05, D14, D20 | OPS/PII | |
| PtSession | D13 | D14, D05 | OPS | |
| EdgeDevice, GateDevice, DeviceCertificate, Heartbeat, DeviceCapability | D23 | D06, D22 | SEC | capabilities declared, not assumed |
| CredentialBinding (QR key, card UID, biometric reference) | D06 | D22 | SEC | templates stay on device where possible (X-12) |
| AccessZone, AccessRule, DenyList | D06 | D22 | SEC | |
| AccessEvent | D06 | D07, D20 | SEC/PII | |
| AntiPassbackRecord | D06 | D22 | SEC | |
| CheckIn | D07 | D13, D20 | PII | distinct from AccessEvent |
| Visitor, DayPass, ShiftSession (front desk) | D07 | D08, D20 | PII/FIN | |
| SyncEnvelopeLog, DeviceSequence, DeadLetter, Quarantine | D22 | D23, ops | OPS | no business data ownership |

## Money, stock and commerce
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Invoice, InvoiceLine, CreditNote | D08 | D09 (event), D20 | FIN | |
| Payment, PaymentAllocation, Refund | D08 | D09, D20 | FIN | |
| ProviderPaymentEvent | D08 | D08 only | FIN/SEC | stored verbatim, deduplicated |
| InstallmentPlan, RecurringBillingSchedule | D08 | D05 | FIN | |
| ExchangeRate, TaxRate, TaxCode, CurrencyRounding | D08 | D09, D10, D12 | FIN | immutable once used |
| Discount, Promotion, PriceList | D08 [P] | D10, D05 | FIN | M-12 |
| ChartOfAccounts, FiscalPeriod | D09 | D08, D18 | FIN | |
| JournalEntry, JournalLine, PostingRule | D09 | D20 | FIN | immutable |
| Sale, SaleLine, RegisterSession, CashMovement | D10 | D08, D11, D20 | FIN | |
| Product, ProductVariant, Barcode | D11 | D10, D12 | OPS | |
| StockMovement (ledger), StockLevel (derived), StockCount | D11 | D10, D12, D09 (event) | FIN/OPS | |
| Supplier, PurchaseOrder, GoodsReceipt, SupplierInvoice | D12 | D11, D09 (event) | FIN | |

## Clinical and wellness
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| ClinicalRecord, Assessment, TreatmentPlan, SessionNote, Attachment | D17 | clinicians only | CLIN | separate schema, role, encryption |
| ApprovedExerciseRestriction | D17 | D15 | CLIN-min | the only clinical contract exposed |
| ExerciseLibrary, WorkoutProgram, WorkoutAssignment, WorkoutLog | D15 | D14, D20 | PII | |
| BodyMeasurement (incl. InBody-type results) | D15 | D14, D16 | PII/health | health-data classification U-11 |
| MealPlan, FoodItem, NutritionLog, DietitianConsult | D16 | D14, D20 | PII/health | |

## Communication and intelligence
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| NotificationTemplate, NotificationRule, NotificationLog, ChannelPreference | D19 | D20 | PII | |
| ReadModel / MaterializedView sets, ReportDefinition, ReportRun | D20 | D21, UI | OPS | built from events |
| AiPromptLog, AiOutput, ModelConfig, Embedding | D21 | D20 | PII/SEC | redaction; no CLIN by default |

## Coverage check (executed)
Every domain code D01–D24 appears in this document (verified by `tools/check_domain_graph.py`). Domains with no sole-owned business tables: **D22** (transport only) and **D20/D21** (derived data only). That is intentional.

## Ownership conflicts to resolve in 1B (not yet decided)
1. **Person vs Member vs Employee vs Lead identity** (M-10): proposed single `Person` owned by D05, with role-specific records. Needs approval.
2. **Discounts and promotions** owner: D08 proposed; D05 and D10 consume. Needs approval (M-12).
3. **File storage metadata** owner: D02 proposed. Needs approval (M-22).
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
# H. Detailed Phase 1B–1F Execution Plan (Database Implementation, in Numbered Doses)

**Nothing below starts without your explicit authorization.** Each phase ends at an approval gate. A dose is a reviewable slice: SQL migrations + Prisma models + executed tests + a short evidence note. A dose is "done" only when its listed tests were **actually run** and their output is attached; otherwise it is reported as "written, not verified".

## Change-control items (need your approval, see G4)
| ID | Change from the Master plan | Reason |
|---|---|---|
| CC-01 | Outbox/Inbox/Idempotency kernel moves from 1D to **1B**, owned by D02 | Events are needed from 1C onward |
| CC-02 | Employee core (D18) and Resource core (D24) move to **1C** | Trainers and classes need them early |
| CC-03 | Add D24 Facility and Asset Management as a domain | Rooms/lockers/equipment have no home |

## Global dose rules
1. Every dose lists the domain(s), tables/groups, constraints, RLS policies, seed data, and tests.
2. Every tenant table gets RLS in the **same** dose that creates it.
3. No dose may add a dependency that breaks the DAG check (`tools/check_domain_graph.py`).
4. Each dose ends with a short report: what was built, what was executed, what failed, what is unverified.
5. Schema files are produced **only from Phase 1B onward and only after you approve Phase 1A**.

---

## Phase 1B: Foundation (D02 kernel, conventions, isolation proof)
| Dose | Content | Exit evidence |
|---|---|---|
| 1B-1 | **Validation environment** (U-10): CI with PostgreSQL 16 + PgBouncer (transaction mode), pinned Prisma/Node versions, lint, migration runner, DAG check in CI | CI green log; versions recorded |
| 1B-2 | Conventions and tooling: ID strategy (UUID v7), money/time types, enum policy, naming lint, raw-SQL migration workflow, drift check Prisma vs DB | Documented and enforced by a failing example |
| 1B-3 | Roles and grants: `app_runtime`, `app_migrator`, reporting, clinic, platform_admin | Privilege tests (cannot bypass RLS, cannot alter ledger) |
| 1B-4 | Tenant and Branch core, BranchSettings (timezone, currency, language), per-tenant sequences | Constraint tests; sequence concurrency test |
| 1B-5 | **RLS framework**: policy template, `set_config` wrapper, fail-closed behavior, tenant-context for jobs | Cross-tenant read/write denial tests; **pooled-connection test** |
| 1B-6 | Kernel: Outbox, Inbox, IdempotencyKey, DomainEventRegistry, relay contract | At-least-once and dedupe tests |
| 1B-7 | AuditLog (append-only) | Immutability test |
| 1B-8 | Isolation test suite generalized: auto-iterates every tenant table and checks policy presence | Suite fails if a table lacks RLS |
| 1B-9 | Phase 1B review pack: verified/unverified list, updated risks | Your approval gate |

## Phase 1C: Identity, Tenancy, People
| Dose | Content | Exit evidence |
|---|---|---|
| 1C-1 | D01 Users, credentials, sessions, refresh tokens, MFA, MobileDevice | Token rotation/reuse tests |
| 1C-2 | D03 Roles, permissions, assignments, scope, approval policy | Deny-by-default tests |
| 1C-3 | D02 TenantSubscription, Plan, Entitlement, PlatformInvoice (separate from tenant finance) | Separation tests (no cross reads) |
| 1C-4 | Person model decision applied (M-10), consent tables | Merge/uniqueness tests |
| 1C-5 | D18 Employee core (CC-02) | RLS + constraint tests |
| 1C-6 | D24 Resource core (CC-02/CC-03) | Overlap exclusion constraint tests |
| 1C-7 | FileObject metadata, tenant-scoped access | Access tests |
| 1C-8 | D14 Trainer profile core | Tests |
| 1C-9 | Phase 1C review pack | Your approval gate |

## Phase 1D: Commercial Core (Members, CRM, Finance, Ledger)
| Dose | Content | Exit evidence |
|---|---|---|
| 1D-1 | D09 Chart of accounts, fiscal periods, JournalEntry/Line, immutability and balance enforcement | Imbalance/mutation rejection tests |
| 1D-2 | D08 Currency, ExchangeRate (immutable), TaxCode/TaxRate | Rounding tests per currency |
| 1D-3 | D08 Invoice, lines, tax lines, credit notes, numbering | Totals = sum of lines tests |
| 1D-4 | D08 Payment, ProviderPaymentEvent, allocation, refunds | Duplicate webhook test; idempotency test |
| 1D-5 | D09 Posting rules and event-to-journal mapping | Reversal and period-lock tests |
| 1D-6 | D05 Member, MembershipPlan, Membership lifecycle, freeze/transfer | State-machine tests |
| 1D-7 | D05 Entitlement snapshot + interface; packs (class/PT) | Entitlement query tests |
| 1D-8 | D04 Leads, pipeline, conversion | Conversion tests |
| 1D-9 | D08 Installments and recurring billing schedules | Schedule tests |
| 1D-10 | Role-based discount/refund limits and approvals (from prototype ideas) | Limit tests |
| 1D-11 | Phase 1D review pack (accountant review recommended) | Your approval gate |

## Phase 1E: Operations (Access, Reception, Classes, Commerce, HR, Notifications)
| Dose | Content | Exit evidence |
|---|---|---|
| 1E-1 | D23 Device registry, capabilities, enrolment, heartbeats | Capability-declaration tests |
| 1E-2 | D06 Credentials, zones, rules, deny list, AccessEvent, AntiPassbackRecord | Decision-matrix tests |
| 1E-3 | D07 CheckIn, visitors, day passes, front-desk shifts | Link AccessEvent->CheckIn tests |
| 1E-4 | D13 Classes, sessions, bookings, waitlist, capacity | Concurrency (overbooking) tests |
| 1E-5 | D14 Availability, assignments, commissions | Calculation tests |
| 1E-6 | D11 Items, stock ledger, locations, counts | Stock never negative unless allowed |
| 1E-7 | D10 Sales, register sessions, returns | Reconciliation tests |
| 1E-8 | D12 Suppliers, POs, receipts, supplier invoices | Three-way match tests |
| 1E-9 | D18 Attendance, shifts, leave, payroll runs | Payroll arithmetic tests (rules by U-08) |
| 1E-10 | D19 Templates, rules, delivery log, preferences | Retry/dedupe tests |
| 1E-11 | D24 Equipment, maintenance, closures | Tests |
| 1E-12 | Phase 1E review pack | Your approval gate |

## Phase 1F: Clinical, Wellness, Edge, Analytics, Hardening
| Dose | Content | Exit evidence |
|---|---|---|
| 1F-1 | D17 Clinical schema, role, encryption, ApprovedExerciseRestriction | Isolation tests (other roles see nothing) |
| 1F-2 | D15 Exercises, programs, logs, measurements; restriction consumption | Contract tests |
| 1F-3 | D16 Nutrition | Tests |
| 1F-4 | D22 Sync envelopes, device sequence, quarantine, dead-letter | Gap/duplicate/replay tests |
| 1F-5 | D06 offline entitlement snapshot generation | Snapshot consistency tests |
| 1F-6 | D20 Read models and report definitions fed by events | Rebuild-from-events test |
| 1F-7 | D21 AI scaffolding: provider abstraction, logs, redaction | PII-redaction tests; no-clinical-access test |
| 1F-8 | Full-suite isolation, performance baselines, backup/restore drill | Executed drill log |
| 1F-9 | Final Phase 1 review pack and Phase 2 proposal | Your approval gate |

## Not scheduled here
Application services, APIs, web admin (Bento Grid dashboard, U-09), mobile apps and GymBridge-Agent code follow in later phases per the Master plan. The earlier request for a dashboard remains open as U-09.
# I. Phase 1A Acceptance Checklist

Tick when you are satisfied. "Evidence" shows what exists now.

## Deliverables present
| # | Item | Evidence | OK |
|---|---|---|---|
| 1 | A. Capability matrix | `A-capability-matrix.md` | [ ] |
| 2 | B. 23-domain architecture + dependency map | `B-domain-architecture.md`; script output: acyclic, 24 nodes, 75 edges | [ ] |
| 3 | C. Glossary and naming | `C-glossary.md` | [ ] |
| 4 | D. Data ownership matrix | `D-data-ownership-matrix.md` | [ ] |
| 5 | E. ADRs | `E-adrs.md` (24, all Proposed) | [ ] |
| 6 | F. Security and financial decisions | `F-security-financial-event-architecture.md` | [ ] |
| 7 | G. Risks and missing requirements | `G-risks-and-missing-requirements.md` | [ ] |
| 8 | H. Phase 1B–1F plan | `H-phase-1b-1f-execution-plan.md` | [ ] |

## Restrictions respected
| # | Restriction | Status |
|---|---|---|
| 9 | No Prisma schema generated | Yes: none exists |
| 10 | No backend/frontend/mobile/Edge production code | Yes. The only code is the documentation check script `tools/check_domain_graph.py` |
| 11 | No silent hardware assumptions | Yes: every device capability is [H] with X-items |
| 12 | No domain omitted | Check: all 24 codes appear in A, B and D (script) |
| 13 | Confirmed vs proposed vs unresolved distinguished | Tags [C]/[P]/[U]/[H] |
| 14 | External integrations needing vendor docs listed | G5 X-01..X-20 |
| 15 | Did not proceed to Phase 1B | Correct |

## Checks actually executed
| Check | Result |
|---|---|
| Domain dependency graph is acyclic | Passed (see `tools/graph-check-output.txt`) |
| All 24 domain codes present in A, B, D | Run at packaging time, result in README |

**Not executed (cannot be, yet):** database behaviour, RLS under PgBouncer, Prisma capability checks, any performance claim. These are scheduled in 1B-1 and 1B-5 and depend on U-10.

## Decisions I need from you to start Phase 1B
Minimum set: **U-01, U-02, U-03/CC-01, U-04/CC-02, U-08, U-10**. The rest can be answered during 1B/1C. Missing requirements M-01, M-02, M-26 are needed in 1B.

## Authorization
Phase 1B starts only after your explicit written authorization: **"Proceed to Phase 1B."**
