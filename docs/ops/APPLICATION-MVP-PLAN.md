# Application layer and MVP execution plan (documentation only, proposal)

> Written 2026-12-02 on the owner instruction of 22:33. **The five gap decisions in section 1 are the owner's binding decisions (for planning).** Everything else is my proposal and approves nothing. No code, migration or phase is authorised by this file: 1C-6, 1C-8 and NestJS are not started, and the owner asked to stop after this document and the decision pack (`docs/ops/OWNER-DECISION-PACK-1C7.md`). It supersedes `docs/phase-2/APPLICATION-SERVICES-PLAN.md` (kept for history; where they differ, this file governs).
> **Source limits.** Read: the earlier plan, the actor trust boundary, the acceptance gate, the deferred register, the gap analysis, `src/`. Not verified: whether the database already holds tenant brand colours or a slogan, whether a lead-source or trial-pass concept exists beyond leads and marketing consent (CAP-D04), and the exact capability ids of notifications and campaigns. Each is marked "to check" below. I give **no dates or sizes**: nothing has been measured.

## 1. Owner decisions on the five competitive gaps (binding for planning, 2026-12-02 22:33)

| # | Gap | Decision |
|---|---|---|
| G1 | Member app branding | Dynamic tenant branding (logo, colours, gym name, slogan) inside **one** unified Flutter member app, for V1. Standalone per-tenant store builds are post-MVP. |
| G2 | Excel or CSV import | **Mandatory for V1** in Web Admin: validated bulk import of members, active memberships, remaining days or sessions, and opening balances, with a dry run that reports errors. |
| G3 | Self-service free trial or guest pass | **Mandatory for V1**: public lead-capture link producing a single-use or time-bound pass (QR or barcode), tied to the CRM and to access rules. |
| G4 | Contextual help and onboarding | Lightweight in-app help links and short guides in V1, never blocking an operational release. |
| G5 | Marketing and retention campaigns | Automated, segmented workflows (expiry reminders, inactive-member win-back, promotional broadcasts) over WhatsApp and push, **strictly gated by marketing consent**. |

## 2. Components

| Component | Role | Technology | Status |
|---|---|---|---|
| API core | NestJS: tenant guard, permission checks, domain services, jobs, outbox relay | NestJS (decided) | Not started. Only library code in `src/` (tenant context, retry policy, actor assertion minting) |
| Identity issuer | Login, session, MFA, phone OTP, signs actor assertions | NestJS, separate deployable (proposal) | Does not exist |
| Web Admin | Every back-office function, the import tool, campaigns, reports, the dashboard (U-09, Bento Grid, still open) | Framework not chosen; decide at P3 | Not started |
| Staff app | Check-in, class roll, POS, quick member lookup | Not chosen; proposal: Flutter, to share code with the member app | Not started |
| Member app | Unified Flutter app with tenant branding, bookings, passes, payments view | Flutter (decided for the member app) | Not started |
| GymBridge-Agent | Local agent at the gym for turnstiles and devices, offline queue | Language not chosen | Not started; hardware not chosen (X items) |

## 3. Phases (proposed order; each exit gate needs CI evidence and then your acceptance)

The database doses a feature needs are named; **a feature cannot ship before its dose is built and accepted.** That makes the critical path run through the database phases, not only through the application.

| Phase | Content | Needs from the database | Exit gate |
|---|---|---|---|
| P0 | NestJS skeleton: config, health, error mapping, request id, logs, OpenAPI; CI job for the app | built doses only | App build, type-check and tests green; `db-ci` still green; run URL, id, SHA, counts |
| P1 | Identity issuer and tenant guard (S-2, S-3, S-4); first real use of `withTenantRetry`; first-owner bootstrap | built (1B, 1C-1..1C-5) | Real login reaches a tenant-scoped call; cross-tenant refusal proved through the API; **independent review of the issuer** |
| P2 | Web Admin shell, Arabic RTL and English, branches, staff, roles, persons; outbox relay and job runner | built | End-to-end tests; RTL and English both rendered; G4 help links wired in this shell |
| P3 | Files and branding: storage adapter (S3-compatible), person photos, tenant branding (G1) | 1C-7 (built, awaiting your acceptance); brand colours and slogan storage **to check** | Signed URL expiry and checksum verified on real bytes; branding visible in a test tenant |
| P4 | Memberships, billing and ledger, instalments (finishes with G2 import) | 1D-1..1D-9 (not built; 1C-6, 1C-8, 1C-9 come first by the current order) | Import dry run and commit tested with errors, repeat runs (idempotent) and a cross-tenant attempt |
| P5 | Access and check-in, then guest pass (G3) and staff app | 1E-1..1E-3 (not built) | Pass single-use and expiry proved; anti-passback and deny list through the API; offline behaviour measured |
| P6 | Notifications, WhatsApp and push, then campaigns (G5) | 1E-10 (not built); marketing consent (CAP-D04, built or planned: **to check**) | No message sent without consent proved by test; provider chosen; opt-out honoured |
| P7 | Member app (Flutter), then GymBridge-Agent, reports and dashboard | 1E, 1F-6 | Per surface, with devices where hardware is chosen |

Order note: Web Admin first because it exercises every domain; the member app comes after the staff app because staff operations are what the gym cannot run without.

## 4. How the application phase unlocks the open security items

| Item | What closes it | What it still needs beyond the code |
|---|---|---|
| **F-4** first-owner bootstrap | P1 onboarding flow: creates the tenant, the first owner and the first sensitive-role holders, under the rule that a sensitive role needs two different people | Your acceptance of the flow; a test that the flow cannot be replayed |
| **F-5 application half** | P1 issuer: authenticates the real person (session, MFA), signs one-time assertions, holds the secret in its own deployable; the database already verifies | **Independent review** (the issuer and the verifier are written by the same author, and three assertions prove three identities the issuer authenticated, not three humans); secret storage and rotation proved on the production host (D-6) |
| **Person merge and unmerge in production** | Needs F-5 closed, the issuer live, the `person.merge` permission assigned through role administration, employees (any status) still merge-blocking, and independent review of 1C-5b (not evidenced today) | Your explicit enablement. P1 alone does **not** enable it |
| R-05, PG-06, PG-07 | P1 is the first business module to use `withTenantRetry`: the policy can be measured on real operations | PG-07 still has open items the application cannot close (TCP keepalive, O-2) |
| Release of resource holds (D13/D24) | Not an application-only item: needs X, Z or W chosen and T1 to T3 passing in 1E | See the decision pack |

## 5. The five gap features: what each needs

| Feature | Application work | Database dependency | Risk to name |
|---|---|---|---|
| G1 branding | Branding read at login; theme applied in the app; logo from a file object | 1C-7 for the logo; colours and slogan storage to check (may need a small dose) | One app for all gyms: a defect or store rejection hits every tenant at once |
| G2 import | Upload, parse, validate, dry run with row-level errors, commit in batches, idempotent re-run, audit, rollback of a failed batch | Memberships (remaining days or sessions) and ledger (opening balances), so P4 | **1C-7 allows only jpeg, png, webp and pdf**, so a CSV or Excel upload cannot be a file object today; the import either parses in memory or needs a new kind by a new migration. Opening balances are financial: they need an accountant-reviewable posting, not a plain insert |
| G3 guest pass | Public lead-capture page; creates a lead and a time-bound pass; QR or barcode; consent captured | Leads and consent (built or planned: to check); access rules and pass validity (1E-2, 1E-3) | A public endpoint is the one place where the tenant cannot come from a session: the tenant must come from a signed link token, never from raw request input; rate limiting and abuse control needed |
| G4 help | Help links and short guides in the Web Admin and apps | none | Content is product work; keep it out of release gates |
| G5 campaigns | Segments, workflows, templates, scheduling, send log, win-back and expiry rules | Notifications (1E-10), consent (CAP-D04), memberships for expiry dates | WhatsApp Business API: provider and template approval needed, cost separate; consent must be proved per recipient, not assumed |

## 6. What is needed from you to start (in order)

1. Rule on the open decisions in the decision pack (1C-7 acceptance, M-22, D-16, D-6, D-17, D-18, 17a, X/Z/W) and authorise 1C-6, 1C-8, 1C-9 when ready, since P4 and P5 stand behind them.
2. Name the production host (D-6): the issuer secret needs a place before P1.
3. Authorise P0 and P1 as a separate, explicit step. Nothing starts from this file.
4. Choose the Web Admin and staff-app frameworks (by P2/P3), and vendors for OTP, storage, email and WhatsApp (ports and fakes can start P0 and P1 without them).
5. Language, market and currency for pricing and content (Arabic RTL first is my proposal).

## 7. Risks

| Id | Risk |
|---|---|
| AR-1 | The issuer secret is symmetric: whoever holds it can act as any actor of any tenant. Separate deployable, own secret store, key ids for rotation. |
| AR-2 | The database has one runtime role, so it cannot tell application components apart. Separation must be enforced and proved in deployment. |
| AR-3 | The critical path runs through the database doses (1C-6, 1C-8, 1C-9, 1D, 1E). Two mandatory features (G2, G3) cannot ship before their doses, so the first usable release is later than the application skeleton suggests. |
| AR-4 | Author-only CI evidence taken as acceptance. Keep "author's run" until independent review. |
| AR-5 | Scope growth: five new mandatory features on top of the plan. Each is gated by your decision and by its dose. |
| AR-6 | Public and consent-gated flows (G3, G5) are where tenant isolation and marketing-consent errors would be most visible; they need their own negative tests. |

Open decisions and approvals are unchanged by this document, apart from the five recorded in section 1.
