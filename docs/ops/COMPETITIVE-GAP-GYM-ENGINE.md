# Competitive gap analysis: gym-engine.com versus Arimasgym (documentation only)

> Written 2026-12-02 on the owner request of 21:46. Recommendations and readings are mine, not decisions. Nothing here authorises a phase.
> **Source limits.** Read on 2026-12-02: the home page, `/integrations`, `/solutions/coaching-and-classes`, `/solutions/gym-reports`. Not read: pricing, attendance, mobile-app, staff-app, membership-management, migration pages. The competitor text is marketing copy; several pages name no concrete report, export, device or payment provider. "Not advertised" is not "does not exist". Our side is read from `docs/phase-1a/A-capability-matrix.md` and the execution plan `H-phase-1b-1f-execution-plan.md`; a row marked "planned" is a data-model plan, not a built feature.

## Where we stand (to my reading of the project log)

| Layer | State |
|---|---|
| Database doses | 15 of 50 built (1B 9 of 9; 1C 6 of 9: 1C-1 to 1C-5 and 1C-7). 1C-7 awaits review; 1C-6, 1C-8, 1C-9 and all of 1D to 1F not started. |
| Application services (NestJS), web admin, member app, staff app, GymBridge agent | Not scheduled. No running service, screen or app exists. Only library code in `src/` (tenant context wrapper, retry policy, actor assertion minting; correction 2026-12-02, see `docs/phase-2/APPLICATION-SERVICES-PLAN.md`). The plan says they "follow in later phases". |
| Verification | CI gate green on the last built dose (1373 SQL assertions, PgBouncer, PG-05). |

The competitor ships web, member and staff apps today. We have a database foundation only, so on "can a gym use it" we are behind by the entire application layer.

## Feature comparison

| Area | gym-engine.com advertises | Our plan | Reading |
|---|---|---|---|
| Members, renewals, payment history | yes | 1D-6, 1D-7 (freeze, transfer, packs) | planned, richer |
| Installments | yes | 1D-9 | planned |
| QR or barcode check-in | yes | 1E-2, 1E-3 | planned |
| Zones, anti-passback, deny list, device registry | not advertised | 1E-1, 1E-2 | planned, beyond |
| Biometric or kiosk hardware | not advertised | hardware-dependent (X items) | open |
| Classes, waitlist, overbooking control | classes and bookings | 1E-4 | planned |
| PT packages and session balance | yes | 1D-7 | planned |
| Trainer schedule, coach assignment | yes | 1C-8, 1E-5 (with commissions) | planned |
| Workout plans | assign a plan | 1F-2 (programs, logs, measurements) | planned |
| Nutrition | summary (calories, macros, water) | 1F-3 | planned |
| Clinical or rehab data | not advertised | 1F-1 (isolated, encrypted) | planned, beyond |
| POS and retail | not advertised | 1E-7 | planned, beyond |
| Inventory, suppliers, purchase orders | not advertised | 1E-6, 1E-8 | planned, beyond |
| Staff leave, attendance, payroll | leave workflow; "advanced HR" unspecified | 1E-9 | planned |
| Accounting ledger, tax, credit notes | not advertised | 1D-1 to 1D-5 | planned, beyond |
| Multi-branch with branch permissions | yes | built in 1B and 1C (branches, role scope) | partly built |
| Tenant isolation proof | not claimed | built (forced RLS, tests) | built |
| Reports and dashboard | KPIs, per-branch | 1F-6 read models, CAP-D20-03 scheduled and exportable | planned |
| Notifications and WhatsApp | WhatsApp, separately billed | 1E-10, provider adapters (vendor not chosen) | planned |
| AI | AI credits | 1F-7 scaffolding (redaction, no clinical access) | planned |
| Offline operation | not advertised | 1F-4, 1F-5 | planned, beyond |
| Arabic RTL and English | yes | CAP-X-01 (all phases; UI not scheduled) | requirement only |

## Gaps: advertised by them, absent from our plan

> **Owner decisions of 2026-12-02 22:33** now cover five of these gaps for application planning: dynamic tenant branding in one Flutter member app (standalone builds post-MVP); Excel or CSV import mandatory for V1; self-service trial or guest pass mandatory for V1; lightweight contextual help in V1; consent-gated retention campaigns. Recorded in `docs/ops/APPLICATION-MVP-PLAN.md`, section 1. The payment provider remains open.

| Gap | Note |
|---|---|
| Branded (white-label) member app per gym | Nothing in the capability matrix. Needs a decision (tenant branding model, store publishing). |
| Excel or CSV data migration tool | No row. Competitor makes it a selling point (export, sample test, go-live check). |
| Campaigns and lead-capture tools | We have leads and marketing consent (CAP-D04), but no campaign or automation capability. They do not advertise it either. |
| Self-service trial sign-up | Tenant lifecycle has a trial state (CAP-D02-05); no sign-up flow is scheduled. |
| Help assistant, video tutorials, training services | Not in scope of any phase. |
| Payment provider choice | `ProviderPaymentEvent` is planned (1D-4); no provider is named on either side. |

## What "ready" needs beyond the database phases (proposal, not a decision)

1. Finish 1C (1C-6, 1C-8, 1C-9) once D-6, D-16, D-17, D-18, 17a and X/Z/W are decided; then 1D, 1E, 1F.
2. A new phase for application services (NestJS API, identity issuer, jobs, outbox relay). Without the issuer, Person merge and unmerge stay not production-enabled.
3. Web admin first (it exercises every domain), then the staff app, then the member app, then the edge agent.
4. Decide the gaps above (white-label, migration tool, sign-up flow) before the application phase plan is written.
5. Arabic RTL, pricing, and support content are product work that needs an owner decision on market and currency.

Open decisions and approvals are unchanged by this document.
