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
