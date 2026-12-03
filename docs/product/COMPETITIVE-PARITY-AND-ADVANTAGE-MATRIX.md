# Competitive parity and advantage matrix: Gym Engine, GymViz, Fit Boost versus Arimasgym (documentation only)

> Written 2026-12-03 on the owner request "Expand Arimas Competitive Benchmark". **Documentation and repository inspection only.** Nothing here authorises a phase, a migration, application code or a purchase. Recommendations, priorities and the roadmap are my proposals, not decisions. All open decisions and acceptance gates stay as they were (D-6, X/Z/W, M-22 a/c/d/e/f/h, entitlement policy, PG-06, PG-07, R-02, R-04, R-05, F-4, the application half of F-5; 1C-6 built but not accepted; 1C-8, 1C-9 and NestJS P0 not authorised).
> It extends, and does not replace, `docs/ops/COMPETITIVE-GAP-GYM-ENGINE.md` (2026-12-02, Gym Engine only). Where the two differ on a Gym Engine fact, this file has the newer reading and says which page it rests on.

## 1. How to read this file

**What "not stated" means.** A dash in a competitor column means the pages I read do not state it. It is **not** evidence that the feature does not exist. I did not assume any unverified capability. Competitor text is marketing copy; several pages are thin or were returned to me as a tool summary of the page, not as raw HTML (stated per source in section 8).

**Competitor cell codes**

| Code | Meaning |
|---|---|
| Y | Stated specifically on an official page I read |
| y | Official page, but thin wording, a truncated line, or a marketing claim with no detail |
| S | Stated as optional, plan-dependent or separately priced/set up |
| T | Third-party site only (no official page read states it) |
| - | Not stated on the pages read |

**Classification** (owner-defined): `PARITY_REQUIRED` (a useful competitor capability Arimas must match), `ARIMAS_ADVANTAGE` (Arimas plan goes beyond, or competitors state nothing), `FUTURE_EXTENSION` (worth keeping open, not required for parity now), `NOT_APPLICABLE` (agency service, organisational certification, or market-specific rule Arimas has not adopted).

**Implementation status** (owner-defined, with the precise meaning I used)

| Status | Meaning here |
|---|---|
| IMPLEMENTED | A migration exists, was built and passed the author's own local and CI runs. **Database layer only.** Not a usable product feature (no API, no screen, no app exists). Not independent evidence. |
| DESIGNED | Documented beyond a one-line plan row (owner decision, plan section, risks named) but nothing built. |
| PLANNED | A capability row or dose exists in the plan; nothing built. |
| VERIFIED | Built, independently reviewed, owner-accepted, and (for a product feature) working end to end. **No row in this file qualifies.** |
| MISSING | Not found in the plan documents I read (capability matrix, execution plan, MVP plan, deferred register, gap analysis). Not a claim that it was rejected. |

A CI success is the author's own run and is not proof of product acceptance. A planned feature is never counted as implemented.

## 2. Where Arimas stands (repository, 2026-12-03)

| Layer | State |
|---|---|
| Database doses | Built: 1B (9 of 9), 1C-1 to 1C-7. 1C-6 (migration 0022, resource core and holds) is built, locally and CI verified by the author, **owner acceptance not given**. 1C-7 accepted as built by the owner. Not authorised: 1C-8, 1C-9. Not started: all of 1D, 1E, 1F. |
| Application services, Web Admin, staff app, member app, GymBridge agent | **None exists.** `src/` holds three library pieces only (tenant context wrapper, retry policy, actor assertion minting). The MVP plan (`docs/ops/APPLICATION-MVP-PLAN.md`) proposes P0 to P7, none authorised. |
| Owner decisions binding for planning (2026-12-02 22:33) | G1 dynamic tenant branding in one Flutter member app (standalone builds post-MVP); G2 Excel/CSV import mandatory V1; G3 self-service trial or guest pass mandatory V1; G4 lightweight contextual help V1; G5 consent-gated retention campaigns. |
| Unchosen | Payment provider, WhatsApp/SMS/push vendors (X-05..X-07), turnstile and biometric hardware (X items), Web Admin and staff-app frameworks, market and currency, pricing, entitlement sizes. |

On "can a gym run on it today", Arimas is behind all three competitors by the whole application layer. The comparison below is therefore about **capability coverage in the plan**, not product readiness.

## 3. Capability inventory: what each competitor states (83 rows)

Source keys and confidence are defined in section 8. Confidence: H = official page read, specific statement; M = official page but thin, truncated, snippet-only or marketing; L = third-party or contradicted elsewhere. GE = Gym Engine, GV = GymViz, FB = Fit Boost.

### A. Membership, attendance, front desk, CRM

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-01 | Member profile and registry (GV adds photo ID, medical notes, national ID, emergency contacts) | Y | Y | Y | GE-H, GV-H, FB-M | H |
| CP-02 | Plans, subscriptions, renewals, payment history | Y | Y | Y | GE-H, GV-H, FB-M | H |
| CP-03 | Expiry flagging and renewal follow-up | Y (follow-up tasks) | y (auto-renewals, reminders) | Y (flags near-expiry) | GE-H, GV-H, FB-M | M |
| CP-04 | Freeze, transfer, session packs | Y (freeze requests in app; packs per prior read) | - | - | GE-M, GE-P1 | M |
| CP-05 | Attendance and check-in log | Y | Y | Y | GE-H, GV-H, FB-M | H |
| CP-06 | Reception view: client file, subscriptions, attendance, follow-up log | Y | - | - | GE-S | H |
| CP-07 | Day pass (GV through POS) and self-service trial or guest pass | - | y (day passes at POS only) | - | GV-H | M |
| CP-08 | Lead capture, pipeline, conversion | - | y (lead-source attribution only; no CRM module) | - | GV-H | M |
| CP-09 | Sales follow-up on assigned clients, outcome and next step | Y | - | - | GE-S | H |
| CP-10 | Waivers and consent capture | - | - | - | none | - |

### B. Payments, POS, accounting, inventory

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-11 | Payment recording, methods, approved refunds and corrections | Y | Y | Y (records each payment) | GE-R, GV-H, FB-M | H |
| CP-12 | Online payment gateways | S (provider support and merchant account to be confirmed) | Y (regional gateways, Stripe, Razorpay named) | - | GE-I, GV-H, GV-F | M |
| CP-13 | Buy-now-pay-later for annual plans | - | Y (one regional provider named) | - | GV-F, GV-H | M |
| CP-14 | Instalments, recurring billing, card retry and staged dunning | y (instalments per prior read) | Y (4-stage retry with messaging) | - | GE-P1, GV-F, GV-H | M |
| CP-15 | Tax invoices, credit notes, numbering | - | y (VAT invoices, receipts) | - | GV-H | M |
| CP-16 | Jurisdiction-specific e-invoicing (UAE FTA, TRN, bilingual invoice) | - | y (snippet) | - | GV-SN | M |
| CP-17 | Double-entry ledger and posting rules | - (accounting page linked, content not stated) | - (customer ledgers only) | - | GE-I, GV-H | M |
| CP-18 | POS: supplements, merchandise, day passes, barcode, VAT receipts | - (a shop page is linked; its nature not verified) | Y | - | GE-H, GV-H | M |
| CP-19 | Inventory, suppliers, purchasing | - | y (auto stock deduction only; no standalone module) | - | GV-H | M |
| CP-20 | Role-based discount and refund limits with approvals | - | - | - | none | - |
| CP-21 | Customer ledger and outstanding balances | Y (outstanding balances report) | Y | - | GE-R, GV-H | H |

### C. Classes, trainers, HR, branches

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-22 | Class scheduling, capacity, waitlist, cancellation rules | Y | Y | y (live schedules, booking in app) | GE-P1, GV-H, FB-A | M |
| CP-23 | PT packages and session booking | Y | Y | - | GE-H, GV-H | H |
| CP-24 | Trainer profile, schedule, client assignment | Y | Y | - | GE-S, GV-H | H |
| CP-25 | Commission splits, payroll export, salary tracking | - | Y (exports and tracking, no full payroll) | - | GV-H | M |
| CP-26 | Staff leave and advance requests with manager review | Y | - | - | GE-S | H |
| CP-27 | Staff attendance logs and shifts | - | Y (attendance logs) | - | GV-H | M |
| CP-28 | Role-based staff access scoped by role and branch | Y | Y (role-based) | - | GE-S, GV-H | H |
| CP-29 | Multi-branch management with branch filtering and consolidated view | Y | Y (stated range two to fifty) | y (claim: small studios to chains) | GE-R, GV-F, FB-Q | M |
| CP-30 | Rooms, equipment, facility holds with overlap prevention | - | - | - | none | - |
| CP-31 | Gym jobs and candidates board | y (navigation item only) | - | - | GE-H | M |

### D. Member, staff, owner and employee apps

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-32 | Member app on iOS and Android | Y | Y (a third party says Android was "coming soon") | Y | GE-M, GV-H, GV-T, FB-A | M |
| CP-33 | Member app: workouts with videos, nutrition, progress | Y | Y (nutrition per member; programs) | y (workouts, progress; no nutrition stated) | GE-M, GV-H, FB-A | H |
| CP-34 | Member requests (freeze, inquiries) with status | Y | - | - | GE-M | H |
| CP-35 | In-app payments | - (page silent on payments) | y (truncated) | - | GE-M, GV-F | M |
| CP-36 | Push and in-app notifications, re-engagement | Y | Y | y (schedule changes only) | GE-M, GV-H, FB-A | M |
| CP-37 | Staff app by role (reception, sales, coach, management) | Y (store listings) | - | - | GE-S, GE-H | H |
| CP-38 | Owner or manager mobile view | y (management role inside staff app) | - | - | GE-S | M |
| CP-39 | Employee self-service (leave, advances) | Y | - | - | GE-S | H |
| CP-40 | Gym-branded app: name, logo, colours on the stores | S (optional, plan-dependent, priced separately) | Y (live in 14 days, claim) | y (websites page says branded app included; app page silent) | GE-M, GE-H, GV-F, FB-W | M |
| CP-41 | Standalone per-tenant store builds and publishing | S (design, publishing, store accounts as a service) | Y (listed under their name) | y | GE-H, GV-F, FB-W | M |

### E. Access control, hardware, offline

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-42 | QR or barcode entry card and check-in | Y | Y | - | GE-H, GV-F | H |
| CP-43 | Biometric devices (fingerprint, face) with named vendors | - (no hardware named) | Y (three vendors named) | - | GE-H, GV-F, GV-H | M |
| CP-44 | Turnstile gate integration (four gate types) | - | Y | - | GV-H | M |
| CP-45 | Auto-deny of lapsed members; zones, anti-passback, deny list | - | y (auto-deny; zones/anti-passback not stated) | - | GV-H, GE-P1 | M |
| CP-46 | Denied scan to messaging renewal link to unlock automation | - | y (snippet; speed claim unverified) | - | GV-SN | L |
| CP-47 | Offline operation | - | y (device "resilience" claim) | - | GV-H, GE-S, FB-Q | M |
| CP-48 | Device registry, capabilities, heartbeats | - | - | - | none | - |

### F. Website, communication, marketing

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-49 | Public gym website, or self-service builder | - | - (homepage: none) | Y (built for the gym by Fit Boost; no self-service editor stated) | FB-W, GV-H | H |
| CP-50 | Branch-specific public pages | - | - | Y | FB-W, FB-Q | H |
| CP-51 | Website connected to the management system and app | - | - | Y (no detail) | FB-W, FB-Q | M |
| CP-52 | Arabic and English interface or content | Y | y (Arabic UI only in snippets and a third party; features page silent) | Y (websites and support) | GE-H, GV-SN, FB-W | M |
| CP-53 | WhatsApp communication | S (external, separate setup and fees) | Y (business API reminders, dunning, broadcasts) | - (contact channel only) | GE-I, GV-H, FB-Q | H |
| CP-54 | SMS and email reminders | y | y (SMS reminders) | - | GE-M, GV-H | M |
| CP-55 | Segmented campaigns and broadcasts, win-back | y (re-engagement in app) | Y (segmented broadcasts) | y (digital marketing tools, no detail) | GE-M, GV-H, FB-Q | M |
| CP-56 | Lead-source attribution and channel return | - | Y (attribution; channel return truncated) | - | GV-H, GV-F | M |
| CP-57 | Opt-in/out, quiet hours, consent gating | - | - | - | none | - |

### G. Agency service workflows (not software features)

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-58 | Graphic design and brand identity | - | - | Y (service) | FB-H, FB-Q | M |
| CP-59 | Video production and editing | - | - | Y (service) | FB-Q, FB-C | M |
| CP-60 | Social media management, content plan, replies | - | - | Y (service) | FB-SM | H |
| CP-61 | Paid media planning and buying | - | - | Y (service) | FB-SM, FB-Q | H |
| CP-62 | Services for online coaches (site, videos, photoshoots, reels) | - | - | y (coach page) | FB-C | M |
| CP-63 | Service-request intake, brief approval, asset library (a software workflow for the above) | - | - | - (not stated; delivered by a team) | FB-Q | M |

### H. Onboarding, support, tenant lifecycle

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-64 | Data migration from Excel | Y (page and tutorial linked; availability not stated) | - | - | GE-H, GE-I | M |
| CP-65 | Setup, data transfer, team training | S (may be priced separately) | y (go-live claim) | Y (full setup and training) | GE-H, GV-H, FB-M | M |
| CP-66 | In-app help, tutorials, support assistant | Y (assistant, tutorials, tour, owner guide) | - | - | GE-H | M |
| CP-67 | 24/7 support in Arabic and English | y (support page) | y (24/7 per third party) | y (claim) | GE-H, GV-T, FB-M | L |
| CP-68 | Tenant software trial or self sign-up | - (quote based) | Y (14-day trial, no card, claim) | - (month to month, no contract) | GE-H, GV-H, FB-H | M |
| CP-69 | SaaS plans, entitlements, tenant billing | y (two plan names, quote only) | y (plans per third party, none on the official page) | y (from a monthly price, per gym) | GE-H, GV-T, FB-Q | L |

### I. Reporting, analytics, AI, integrations

| ID | Capability | GE | GV | FB | Sources | Conf. |
|---|---|---|---|---|---|---|
| CP-70 | Operational dashboard (active members, attendance, revenue growth) | Y | Y | y ("real-time analytics" claim) | GE-H, GV-H, FB-H | M |
| CP-71 | Financial and renewal reports scoped by branch and permission | Y | Y | Y (daily, weekly, monthly) | GE-R, GV-H, FB-M | H |
| CP-72 | XLSX and PDF export, scheduled reports | - | Y (export) | - | GV-H | M |
| CP-73 | Peak-hour and occupancy analytics | - | Y | - | GV-H | M |
| CP-74 | Trainer revenue report | - | Y | - | GV-F | M |
| CP-75 | Churn-risk and retention analytics | - | Y | y (retention case study, mechanism not described) | GV-F, FB-M | M |
| CP-76 | AI insights, attendance forecast, upsell hints | S (usage-based credits) | y ("recently shipped") | - | GE-H, GV-H | M |
| CP-77 | Structured workout programs and plans | Y | Y | y | GE-M, GV-H, FB-A | H |
| CP-78 | Nutrition plans | Y | Y | - | GE-M, GV-H | H |
| CP-79 | Clinical or rehab data with isolation | - | - | - | none | - |
| CP-80 | Public API and tenant webhooks | S (custom API scoped separately) | T (custom integrations on top plan) | - | GE-I, GV-T | M |
| CP-81 | Third-party integrations (calendar, identity, regional ID) | - | Y (named list) | - | GV-H | M |
| CP-82 | Security certifications (ISO claims) | - | y (claim on homepage) | - | GV-H | L |
| CP-83 | Commercial packaging (quote only, public price, or "from" price) | quote | third-party prices only | "from" monthly price | GE-H, GV-T, FB-Q | L |

## 4. Arimas mapping, classification and status

Priority is **my proposal**: P1 needed for a first usable release in the owner's V1 sense; P2 needed soon after for parity; P3 differentiator or extension; P4 not planned or not applicable. Dependencies name doses, capability ids, owner decisions and open items. "App" means the application layer, which does not exist yet.

| ID | Class | Arimas domain / capability | Phase / dose | Status | Pri. | Depends on / open items |
|---|---|---|---|---|---|---|
| CP-01 | PARITY_REQUIRED | D05, person registry (D01) | 1C-4 built; 1D-6 | IMPLEMENTED (person, consent: database); PLANNED (member) | P1 | 1D-6. Medical notes belong in the isolated clinical schema (1F-1), not on the member profile |
| CP-02 | PARITY_REQUIRED | D05 | 1D-6, 1D-7 | PLANNED | P1 | 1C-8, 1C-9 order; 1D-1 to 1D-5 |
| CP-03 | PARITY_REQUIRED | D05, CAP-D19-03 | 1D-6, 1E-10; G5 | DESIGNED (G5) | P1 | Consent (CAP-D19-05), provider choice |
| CP-04 | ARIMAS_ADVANTAGE | D05 | 1D-6, 1D-7 (freeze, transfer, packs) | PLANNED | P2 | State-machine tests planned |
| CP-05 | PARITY_REQUIRED | D07 | 1E-3 | PLANNED | P1 | 1E-1, 1E-2 |
| CP-06 | PARITY_REQUIRED | D07 | 1E-3; Web Admin (P2) | PLANNED | P2 | App layer |
| CP-07 | ARIMAS_ADVANTAGE | CAP-D04, G3 | P5 with 1D-8, 1E-2, 1E-3 | DESIGNED (owner decision G3) | P1 | Tenant must come from a signed link token (AR-6); rate limiting; consent |
| CP-08 | PARITY_REQUIRED | CAP-D04-01, CAP-D04-02 | 1D-8 | PLANNED | P1 | 1D-6 |
| CP-09 | PARITY_REQUIRED | D04 | 1D-8; staff app (P5) | PLANNED | P2 | Staff app framework not chosen |
| CP-10 | ARIMAS_ADVANTAGE | CAP-D05-06 | 1D | PLANNED | P2 | Consent tables (1C-4) built |
| CP-11 | PARITY_REQUIRED | D08 | 1D-4 | PLANNED | P1 | Idempotent webhook handling (CAP-D08-09) |
| CP-12 | PARITY_REQUIRED | D08 | 1D-4 (ProviderPaymentEvent) | PLANNED; provider not chosen | P1 | **Owner decision: payment provider and merchant account** |
| CP-13 | FUTURE_EXTENSION | D08 | not scheduled | MISSING | P3 | Market and provider decision; GV names a regional provider only |
| CP-14 | PARITY_REQUIRED | D08, D19 | 1D-9, 1E-10 | PLANNED | P2 | WhatsApp vendor; consent per recipient |
| CP-15 | PARITY_REQUIRED | D08 | 1D-2, 1D-3 | PLANNED | P1 | Statutory rules U-08 |
| CP-16 | NOT_APPLICABLE | D08 tax | n/a until market chosen | PLANNED (generic tax engine only) | P4 | Owner decision on market; rules are jurisdiction-specific |
| CP-17 | ARIMAS_ADVANTAGE | D09 | 1D-1, 1D-5 | PLANNED | P1 | Accountant review recommended (1D-11) |
| CP-18 | PARITY_REQUIRED | D10 | 1E-7 | PLANNED | P2 | 1E-6 |
| CP-19 | ARIMAS_ADVANTAGE | D11, D12 | 1E-6, 1E-8 | PLANNED | P3 | Three-way match tests planned |
| CP-20 | ARIMAS_ADVANTAGE | D08 | 1D-10 | PLANNED | P2 | Roles (1C-2) built |
| CP-21 | PARITY_REQUIRED | D08 | 1D-3, 1D-4 | PLANNED | P1 | |
| CP-22 | PARITY_REQUIRED | D13 | 1E-4 | PLANNED | P1 | Overbooking concurrency tests planned; 1C-6 resources built |
| CP-23 | PARITY_REQUIRED | D05, D13, D14 | 1D-7, 1E-4, 1E-5 | PLANNED | P2 | 1C-8 |
| CP-24 | PARITY_REQUIRED | D14 | 1C-8 (not authorised), 1E-5 | PLANNED | P2 | **1C-8 authorisation** |
| CP-25 | PARITY_REQUIRED | CAP-D14-04, CAP-D18-03..05 | 1E-5, 1E-9 | PLANNED | P2 | Statutory payroll rules U-08 |
| CP-26 | PARITY_REQUIRED | D18 | 1E-9 | PLANNED (employee core built, 1C-5) | P2 | |
| CP-27 | PARITY_REQUIRED | D18 | 1E-9 | PLANNED | P2 | |
| CP-28 | PARITY_REQUIRED | D03 | 1C-2, 1C-5 | IMPLEMENTED (database); app guard not built | P1 | App P1 (tenant guard, permission service) |
| CP-29 | PARITY_REQUIRED | D02 | 1B-4 built; reports 1F-6 | IMPLEMENTED (branches, database) | P1 | |
| CP-30 | ARIMAS_ADVANTAGE | D24 | 1C-6 | IMPLEMENTED (built, **not accepted**) | P3 | D-6 on the target host; X/Z/W before release is enabled |
| CP-31 | FUTURE_EXTENSION | none | none | MISSING | P4 | Navigation item only; nature unverified |
| CP-32 | PARITY_REQUIRED | Member app (Flutter, decided) | P7 | PLANNED | P1 | App P0 to P2; vendor decisions |
| CP-33 | PARITY_REQUIRED | D15, D16 | 1F-2, 1F-3 | PLANNED | P2 | |
| CP-34 | PARITY_REQUIRED | D05 + app | 1D-6; P7 | PLANNED | P3 | |
| CP-35 | PARITY_REQUIRED | D08 + app | 1D-4; P7 | PLANNED (payments view only); MISSING (in-app payment) | P2 | Provider decision; mobile payment flow not in plan |
| CP-36 | PARITY_REQUIRED | D19 | 1E-10; P6 | PLANNED | P2 | Push vendor |
| CP-37 | PARITY_REQUIRED | Staff app | P5 | PLANNED | P1 | Framework not chosen (proposal: Flutter) |
| CP-38 | FUTURE_EXTENSION | CAP-D20-04 (Bento Grid, U-09 deferred) | Phase 4 | MISSING (mobile owner view) | P3 | Web Admin first |
| CP-39 | PARITY_REQUIRED | D18 + staff app | 1E-9; P5 | PLANNED (data); MISSING (self-service screens) | P3 | |
| CP-40 | PARITY_REQUIRED | G1 | P3 | DESIGNED | P1 | 1C-7 for the logo; brand colours and slogan storage **to check**; one-app risk (defect hits every tenant) |
| CP-41 | FUTURE_EXTENSION | G1 | post-MVP (owner) | MISSING by decision | P3 | Store accounts and publishing model |
| CP-42 | PARITY_REQUIRED | D06 | 1E-2, 1E-3 | PLANNED | P1 | |
| CP-43 | PARITY_REQUIRED | D23 | 1E-1; GymBridge (P7) | PLANNED | P2 | **Hardware not chosen (X items)** |
| CP-44 | PARITY_REQUIRED | CAP-D23-01 GateDevice | 1E-1 | PLANNED | P2 | X items |
| CP-45 | ARIMAS_ADVANTAGE | D06 | 1E-2 (zones, anti-passback, deny list) | PLANNED | P2 | Decision-matrix tests planned |
| CP-46 | FUTURE_EXTENSION | D06 + D19 + D08 | composition of 1E-2, 1E-10, 1D-4 | MISSING (as a flow) | P3 | Speed claim unverified; needs provider, consent, device latency measured |
| CP-47 | ARIMAS_ADVANTAGE | D22, CAP-D06-05 | 1F-4, 1F-5 | PLANNED | P2 | GymBridge; offline behaviour must be measured |
| CP-48 | ARIMAS_ADVANTAGE | D23 | 1E-1 | PLANNED | P2 | |
| CP-49 | FUTURE_EXTENSION | none (G3 public page only) | none | MISSING | P3 | CP-50, CP-51; public tenant-from-token rule (AR-6) |
| CP-50 | FUTURE_EXTENSION | D02 branches (built) | none | MISSING | P3 | |
| CP-51 | PARITY_REQUIRED | G3 | P5 | DESIGNED (lead-capture link feeds CRM) | P1 | CP-08 |
| CP-52 | PARITY_REQUIRED | CAP-X-01 | all phases; Web Admin P2 | PLANNED (requirement only; no UI exists) | P1 | |
| CP-53 | PARITY_REQUIRED | CAP-D19-01, CAP-D19-04 | 1E-10; P6 | PLANNED; vendor not chosen | P2 | X-05..X-07; template approval and cost are separate |
| CP-54 | PARITY_REQUIRED | CAP-D19-01 | 1E-10 | PLANNED | P2 | |
| CP-55 | PARITY_REQUIRED | G5 | P6 | DESIGNED | P2 | Consent proved per recipient; provider |
| CP-56 | PARITY_REQUIRED | CAP-D04-01, D20 | 1D-8, 1F-6 | PLANNED | P3 | |
| CP-57 | ARIMAS_ADVANTAGE | CAP-D19-05, consent tables | 1C-4 built; 1E-10 | IMPLEMENTED (consent tables); PLANNED (opt-out, quiet hours) | P1 | Gate for every campaign |
| CP-58 to CP-62 | NOT_APPLICABLE | none | none | MISSING (by nature: agency delivery) | P4 | Professional services, not product software |
| CP-63 | FUTURE_EXTENSION | none | none | MISSING | P4 | Only if Arimas ever offers creative services |
| CP-64 | PARITY_REQUIRED | G2 | P4 | DESIGNED | P1 | **1C-7 allows only jpeg, png, webp, pdf**, so a CSV cannot be a file object today; opening balances need an accountant-reviewable posting |
| CP-65 | FUTURE_EXTENSION | G4 (help only) | P2 | DESIGNED (G4 only) | P3 | Setup and training as a service is an owner business decision |
| CP-66 | PARITY_REQUIRED | G4 | P2 | DESIGNED (lightweight links and guides); MISSING (assistant) | P3 | Content is product work |
| CP-67 | NOT_APPLICABLE | none | none | MISSING (operational service) | P4 | Owner decision on market and support model |
| CP-68 | PARITY_REQUIRED | CAP-D02-05, F-4 | 1C; onboarding in P1 | PLANNED (lifecycle state); MISSING (self sign-up flow, per gap analysis) | P2 | F-4 stays open |
| CP-69 | ARIMAS_ADVANTAGE | CAP-D02-03, CAP-D02-04 | 1C-3 | IMPLEMENTED (database) | P1 | Entitlement and plan sizes UNKNOWN; owner owes provisioning |
| CP-70 | PARITY_REQUIRED | CAP-D20-01 | 1F-6; UI Phase 4 | PLANNED | P2 | U-09 open |
| CP-71 | PARITY_REQUIRED | D20, D08 | 1F-6; `app_reporting` role built (1B-3) | PLANNED | P2 | |
| CP-72 | PARITY_REQUIRED | CAP-D20-03 | 1F-6 | PLANNED | P2 | |
| CP-73 | FUTURE_EXTENSION | CAP-D20-02 read models | 1F-6 (not specified) | PLANNED (generic); MISSING (specific reports) | P3 | Attendance data (1E-3) |
| CP-74 | PARITY_REQUIRED | D20, D14 | 1F-6 | PLANNED | P3 | |
| CP-75 | FUTURE_EXTENSION | CAP-D21-01 | post-1F | PLANNED; scope open (M-20) | P3 | Basic inactive-member lists come with G5 |
| CP-76 | FUTURE_EXTENSION | D21 | post-1F; scaffolding 1F-7 | PLANNED (scaffolding only) | P3 | M-20; PII redaction and no clinical access by design |
| CP-77 | PARITY_REQUIRED | D15 | 1F-2 | PLANNED | P2 | |
| CP-78 | PARITY_REQUIRED | D16 | 1F-3 | PLANNED | P3 | |
| CP-79 | ARIMAS_ADVANTAGE | D17 | 1F-1 (isolated, encrypted) | PLANNED | P3 | U-11 retention rules |
| CP-80 | FUTURE_EXTENSION | CAP-X-08 | later; outbox and inbox built (1B-6) | PLANNED (later); [U] M-25 | P3 | Versioning policy |
| CP-81 | FUTURE_EXTENSION | none | none | MISSING | P4 | |
| CP-82 | NOT_APPLICABLE | none | none | n/a (organisational claim) | P4 | Arimas has forced row-level security and tests (author's CI), which is not a certification |
| CP-83 | NOT_APPLICABLE | pricing | none | n/a (owner decision) | P4 | Market, currency, plan sizes open |

## 5. Shared, competitor-specific and Arimas capabilities

**Stated by all three competitors (strongest parity targets).** Member registry, subscriptions and renewals, attendance records, payment recording, reports on income and renewals, member app on iOS and Android, class booking with live schedules, workout tracking and progress. Arimas has every one in the plan; **none of them is usable yet** because the application layer is absent.

**Stated by two of three.** Role and branch scoped access (GE, GV), multi-branch (GE, GV, FB as a claim), trainer and PT management (GE, GV), nutrition plans (GE, GV), QR entry (GE, GV), reminders and re-engagement messages (GE, GV), bilingual Arabic and English (GE, FB, GV in snippets), staged follow-up and renewal outreach (GE, GV).

**Gym Engine only.** Role-based staff app with store listings, leave and advance requests, reception follow-up log, member freeze requests, Excel migration page, in-app support assistant and tutorials, branded app as an optional paid service, WhatsApp and AI as separately priced add-ons, a jobs board and a shop link (nature unverified).

**GymViz only.** Biometric devices with three named vendors, four turnstile types, POS with auto stock deduction and receipts, regional payment gateways and BNPL, four-stage dunning, commission and payroll exports, churn prediction, peak-hour heatmaps, trainer revenue, lead-source attribution, XLSX and PDF export, 14-day trial, a regional tax-invoice format, and certification claims.

**Fit Boost only.** Bilingual gym websites with a page per branch, graphic design, video production, social media management, paid media planning, online-coach marketing, full setup and team training, month-to-month terms. Its software is the thinnest of the three on the pages read (members, attendance, subscriptions, payments, reports, a member app).

**Arimas advantages stated in the plan (all still plan or database-layer only).** Forced row-level tenant isolation with cross-tenant denial tests (built, author's CI); append-only audit and a trusted-actor model (built); consent tables and opt-in gating before any campaign (built tables; flows planned); double-entry ledger with immutability, credit notes, numbering and period locks (planned); resource holds with an exclusion constraint for overlap (built, not accepted); zones, anti-passback and deny list beyond simple auto-deny (planned); offline entitlement snapshots and sync envelopes (planned); isolated, encrypted clinical data (planned); role-based discount and refund limits (planned); SaaS plans, entitlements and platform billing separate from tenant finance (built, database); owner-decided self-service trial pass and mandatory import (designed).

## 6. Missing capability register

"Missing" means not found in the plan documents I read. Each item is a candidate for an owner decision, not an approved work item.

| ID | Missing capability | Seen at | Proposed class | Proposed priority | Dependency / why not simply added |
|---|---|---|---|---|---|
| MC-01 | Public gym website and branch pages (CP-49, CP-50) | FB | FUTURE_EXTENSION | P3 | Public endpoints need tenant from a signed token (AR-6); Arimas needs a decision on builder versus hosted pages |
| MC-02 | In-app payment flow in the member app (CP-35) | GV (thin), none confirmed | PARITY_REQUIRED | P2 | Payment provider decision; 1D-4 |
| MC-03 | Owner or manager mobile view (CP-38) | GE (inside staff app) | FUTURE_EXTENSION | P3 | Web Admin and 1F-6 first; U-09 open |
| MC-04 | Employee self-service screens (CP-39) | GE | PARITY_REQUIRED | P3 | 1E-9 data first |
| MC-05 | Public API and tenant webhooks (CP-80) | GE (scoped separately), GV (third party) | FUTURE_EXTENSION | P3 | CAP-X-08 [U] M-25 |
| MC-06 | BNPL (CP-13) | GV | FUTURE_EXTENSION | P3 | Market and provider |
| MC-07 | Denied-scan renewal automation (CP-46) | GV (claim) | FUTURE_EXTENSION | P3 | 1E-2, 1E-10, provider, measured device latency |
| MC-08 | Specific occupancy and peak-hour reports (CP-73) | GV | FUTURE_EXTENSION | P3 | 1E-3 attendance data; 1F-6 |
| MC-09 | In-app support assistant (CP-66) | GE | FUTURE_EXTENSION | P4 | G4 is links and guides only |
| MC-10 | Self sign-up and onboarding flow for new tenants (CP-68) | GV | PARITY_REQUIRED | P2 | F-4, P1 onboarding |
| MC-11 | Third-party integrations such as calendar and identity (CP-81) | GV | FUTURE_EXTENSION | P4 | MC-05 |
| MC-12 | Standalone per-tenant store builds (CP-41) | GE (service), GV, FB | FUTURE_EXTENSION | P3 | **Owner decision G1: post-MVP** |
| MC-13 | Creative service request and asset workflow (CP-63) | FB | FUTURE_EXTENSION | P4 | Only if Arimas sells services |
| MC-14 | Setup, data transfer and training service (CP-65) | GE, GV, FB | FUTURE_EXTENSION | P3 | Business model decision, not engineering |

Items **in the plan but blocked by an unmade decision**: payment provider (CP-12, CP-35), messaging vendors (CP-53), turnstile and biometric hardware (CP-43, CP-44), staff-app and Web Admin frameworks (CP-37), market, currency and tax rules (CP-15, CP-16, CP-83), M-20 AI scope (CP-75, CP-76). Each is an owner or vendor decision that this document does not make.

## 7. Suggested phased roadmap (proposal; authorises nothing)

This maps parity onto the **existing** order and does not change it. Every stage needs its dose built, the author's CI evidence, independent review where the plan demands it, and your acceptance. Nothing starts from this file.

| Stage | Aim | Contents (existing ids) | Parity reached | Needs from you first |
|---|---|---|---|---|
| R0 (now) | Finish the database foundation | 1C-6 acceptance, 1C-8, 1C-9; D-6, X/Z/W, M-22 open items | none visible | Rulings and authorisations already listed in the decision pack |
| R1 | Membership, money, reports | App P0 to P2, 1D-1 to 1D-9, G2 import, G1 branding, Web Admin shell | CP-01, 02, 11, 15, 21, 28, 29, 52, 64; the common core of all three | Payment provider; Web Admin framework; market and currency |
| R2 | Front desk, classes, staff | 1E-1 to 1E-5, 1E-9, staff app, G3 guest pass | CP-05 to 09, 22 to 27, 37, 42, 51 | Hardware class (X); staff-app framework |
| R3 | Communication and growth | 1E-10, G5 campaigns, dunning, lead attribution, member app | CP-03, 14, 35, 36, 53 to 56, 32 to 34 | WhatsApp, SMS, push vendors; template approval |
| R4 | Access hardware and offline | Device adapters, GymBridge, 1F-4, 1F-5, 1E-2 rules | CP-43 to 45, 47, 48 (GV parity plus Arimas extras) | Named devices, tested on real hardware |
| R5 | Insight | 1F-6, 1F-2, 1F-3, 1F-7 scaffolding | CP-70 to 74, 77, 78; later 75, 76 | M-20 AI scope |
| R6 | Extensions | MC-01 to MC-14 as chosen | Fit Boost's website surface, public API, owner mobile view, standalone builds | Owner prioritisation |

**Critical path note.** Two V1-mandatory features (G2 import, G3 guest pass) cannot ship before their database doses, so the first usable release is later than an application skeleton alone suggests (AR-3 in the MVP plan). I give no dates or sizes; nothing has been measured.

## 8. Evidence register

Read on **2026-12-03** unless stated. "Fetched" means I opened the page with the fetch tool, which returns a model summary of the page, not the raw HTML, so detail can be lost. "Snippet" means only a search-result excerpt of that page, not opened. I copied no competitor code, wording or branding; the table above paraphrases. I did not download or reproduce any competitor images.

| Key | URL | Method | Confidence | Notes |
|---|---|---|---|---|
| GE-H | https://gym-engine.com/ | Fetched | High for what is listed, Medium for depth | Navigation, apps, add-ons, plans, hardware note, support assistant |
| GE-S | https://gym-engine.com/solutions/staff-app | Fetched | High | Roles, leave and advance requests; offline not mentioned |
| GE-I | https://gym-engine.com/integrations | Fetched | High | Nothing stated as generally available; each item needs confirmation or separate scope |
| GE-M | https://gym-engine.com/solutions/mobile-app | Fetched | High | Member app and branded app; payments not mentioned |
| GE-R | https://gym-engine.com/solutions/gym-reports | Fetched | Medium | Names no dashboard, export or scheduled report |
| GE-P1 | https://gym-engine.com/ and `/integrations`, `/solutions/coaching-and-classes`, `/solutions/gym-reports` | Read 2026-12-02, recorded in `docs/ops/COMPETITIVE-GAP-GYM-ENGINE.md` | Medium | Not re-read; classes and instalment facts rest on it |
| GE-not read | `/pricing`, `/solutions/attendance`, `/solutions/membership-management`, `/migration`, `/data-and-access`, `/shop`, `/jobs`, `/customers`, `/support`, `/resources` | Not read | n/a | Rows citing only the home navigation are Medium |
| GV-H | https://gymviz.app/ | Fetched | Medium | Module list is marketing; includes certification and "recently shipped" AI claims |
| GV-F | https://gymviz.app/features | Fetched | Medium | Several lines truncated by the page; no tiers listed |
| GV-SN | gymviz.app pages `/features/gym-mobile-app`, `/solutions`, `/locations/dubai`, `/gym-software-with-door-access`, `/compare/gymviz-vs-gymroute`, `/compare/gymviz-vs-simple-logic`, `/best-gym-management-software`, `/gym-management-software-dubai` | Search snippets only | Medium to Low | Comparison pages are self-promotional; speed and ranking claims unverified |
| GV-T | techyorker.com, positioniseverything.net, freedom251.com listings of GymViz | Search snippets | Low | Source of plan prices and the Android "coming soon" remark; the official pages I read list no plan prices, so treat these as unconfirmed |
| FB-H | https://www.fitboost.website/ | Fetched | Medium | Headings without descriptions; marketing statistics |
| FB-M | https://www.fitboost.website/en/services/gym-management-system | Fetched | High | Core modules; says no hardware or integrations mentioned |
| FB-A | https://www.fitboost.website/en/services/gym-member-app | Fetched | High | Does not state white-label, payments, offline |
| FB-W | https://www.fitboost.website/en/services/gym-websites | Fetched | High | Branch pages; branded app included; no builder, booking, SEO or payments stated |
| FB-SM | https://www.fitboost.website/en/services/gym-social-media | Fetched | High | Service list |
| FB-C | https://www.fitboost.website/en/coach | Fetched | Medium | Aimed at online coaches; not software |
| FB-Q | https://www.fitboost.website/en/faq | Fetched | High | Price starts at a stated monthly figure; offline, hardware and third-party integrations not addressed; WhatsApp only as a contact channel |
| FB-not read | `/en/services/gym-graphic-design`, `/en/services/gym-video-production`, `/en/boost-now`, `/en/about`, `/en/portfolio`, `/en/blog`, `/en/contact` | Not read | n/a | Design and video rows rest on the FAQ and footer text |

**Caveats that change how a row should be read**
- Case-study figures on the Fit Boost pages (member growth, revenue, retention) are credited by the page to a bundle of website, marketing, retention system and social media, not to the software. I did not use them as a feature claim.
- Fit Boost's websites page says a branded app is included; its member-app page does not state branding. I recorded the claim as thin (`y`).
- GymViz's official pages I opened list no price plans; the plan prices seen elsewhere are third-party and unconfirmed. I left prices out of the matrix.
- GymViz regional tax and gateway items (CP-13, CP-16) are market-specific; Arimas has not chosen a market.

## 9. What this document does not change

Documentation only. No SQL, migration, Prisma schema, application code, test or CI file was edited; no migration was renumbered or modified. No phase was authorised or started. Every open decision and acceptance gate in `docs/PROJECT-LOG.md`, `docs/ops/OWNER-DECISION-PACK-1C7.md` and `docs/ops/DEFERRED-FEATURES-REGISTER.md` is unchanged. Nothing is committed.

## 10. Counts (computed from section 4 by script; CP-58 to CP-62 counted individually)

| Measure | Count |
|---|---|
| Capabilities inventoried | 83 |
| PARITY_REQUIRED | 47 |
| ARIMAS_ADVANTAGE | 13 |
| FUTURE_EXTENSION | 14 |
| NOT_APPLICABLE | 9 (CP-16, CP-58 to CP-62, CP-67, CP-82, CP-83) |
| Rows with any IMPLEMENTED part (database layer only) | 6 (CP-01, CP-28, CP-29, CP-30, CP-57, CP-69) |
| VERIFIED | 0 |
| Missing capability register entries | 14 (MC-01 to MC-14) |

These counts describe plan coverage, not product readiness: no feature in this file works end to end, because no application layer exists.
