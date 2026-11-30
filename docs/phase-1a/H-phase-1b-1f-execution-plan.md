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
