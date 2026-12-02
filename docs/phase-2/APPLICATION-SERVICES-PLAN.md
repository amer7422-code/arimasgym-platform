# Application services plan (documentation only, proposal)

> **SUPERSEDED 2026-12-02 22:50 by `docs/ops/APPLICATION-MVP-PLAN.md`** (which records the owner's five gap decisions). Kept for history; where they differ, the MVP plan governs.

> Written 2026-12-02 on the owner choice "application-services planning, documentation only". Everything below is a **proposal by me, not a decision**. It authorises no phase, no code, no migration, and does not change any gate. 1C-6 and 1C-8 stay not authorised; D-6, D-16, D-17, D-18, 17a and X/Z/W stay open; M-22 values stay provisional.
> **Sources read:** `docs/ops/COMPETITIVE-GAP-GYM-ENGINE.md`, `docs/phase-1a/H-phase-1b-1f-execution-plan.md` (line on application layer), `docs/phase-1b/ACCEPTANCE-GATE.md` (PG-06, PG-07, R-02, R-04, R-05, F-4), `docs/phase-1c/ACTOR-TRUST-BOUNDARY.md`, `src/db/*`, `src/security/actor-assertion.ts`. Not re-read: the capability matrix rows (I cite dose ids, not CAP ids, except where already named in the gap analysis).

## 1. What exists today (correction to the gap analysis)

The gap analysis said the application layer is "nothing exists". That is too strong. In `src/` there are three small pieces, all library code, none a running service:

| Piece | File | State |
|---|---|---|
| Tenant context wrapper `withTenant` (transaction-local `core.set_tenant`) | `src/db/tenant-context.ts` | Tested against real Prisma 6.19.3, direct and PgBouncer (PG-02..PG-05 accepted). Used by no business module yet. |
| Retry and error mapping `withTenantRetry` | `src/db/retry.ts` | Policy accepted 2026-12-01 (R-05 stays open until a real module uses it). |
| Actor assertion minting (HMAC, 1 to 300 s life, one-time id) | `src/security/actor-assertion.ts` | Signs only. **Authenticates no one.** The issuer service does not exist. |

No HTTP server, no controllers, no session, no login, no jobs, no outbox relay, no storage adapter, no UI. The gap analysis table row is corrected here; the analysis file itself is amended in the same commit.

## 2. Principles carried from the database phases

1. The tenant id and the actor id come only from the authenticated session, never from request input. Every tenant query goes through `withTenant`.
2. Retry only as the accepted policy says (CONFLICT up to 4 attempts; UNKNOWN_OUTCOME only if the caller declares the operation idempotent).
3. Sensitive actions (person merge and unmerge, and later others) are not enabled in a real environment until F-5 is closed with independent evidence. That needs the issuer and the application half.
4. The database has one runtime role, so it cannot separate application components from each other. Component separation must be done in the application and in deployment.
5. Evidence rule from the Master Prompt: no result is claimed without run URL, run id, commit SHA, job results and counts; otherwise it is labelled NOT RUN or LOCAL ONLY.

## 3. Proposed service foundation (build before any screen)

| # | Component | Why first | Depends on | Open decision |
|---|---|---|---|---|
| S-1 | API skeleton (NestJS): config, health, error mapping, request id, structured logs, OpenAPI | Everything else hangs on it | none | none |
| S-2 | Tenant request guard: resolves tenant and actor from the session, opens `withTenant`, rejects missing context | Makes principle 1 structural | S-1, S-3 | none |
| S-3 | Identity issuer: login, session, MFA, phone OTP through an `OtpSender` port (Sudan, U-08), signs actor assertions, holds the secret | Without it, no real person can act and F-5 cannot close | S-1 | D-6 (where the secret lives); OTP vendor not chosen |
| S-4 | Permission check service: role, scope (tenant, branch, department), tenant permission ceiling, custom roles | The database stores the rules; the API must apply them on every request | S-2 | D-18 (department scope beyond TENANT/BRANCHES) |
| S-5 | Outbox relay worker (uses the `app_relay` role) with at-least-once and dedupe | Events and notifications wait on it | S-1 | none |
| S-6 | Job runner (scheduled and retryable) | Reports, reminders, expiries | S-5 | none |
| S-7 | Storage adapter (S3-compatible port; signed URLs; checksum and content-type verification against real bytes) | 1C-7 proves metadata only; the bytes need this | S-1 | M-22 values not confirmed; provider not chosen |
| S-8 | First-owner bootstrap and tenant onboarding (follow-up F-4) | A tenant cannot exist for a real gym without it | S-3 | self-service trial sign-up (gap list) |
| S-9 | Reporting service on read models (role `app_reporting`) | Dashboards and exports | S-4, 1F-6 | none |

## 4. Domain services (follow the database doses)

A domain service is planned only after its dose is built and accepted. The mapping below uses dose ids from the existing plan; none is scheduled.

| Service | Database dose it needs | Notes |
|---|---|---|
| Branches, staff, roles, employees | 1B, 1C-1..1C-5 (built) | First candidates; no new dose needed |
| Persons, relationships, merge and unmerge | 1C-4, 1C-5 (built) | Merge and unmerge stay disabled until F-5 closed |
| Files and photos | 1C-7 (built, awaiting review) | Needs S-7 |
| Coaches and schedule | 1C-8 (not authorised), 1E-5 | |
| Memberships, freeze, transfer, packs, PT balance | 1D-6, 1D-7 | |
| Billing, instalments, ledger, tax, credit notes | 1D-1..1D-5, 1D-9 | Payment provider not chosen |
| Access control and check-in (QR, zones, anti-passback) | 1E-1..1E-3 | Edge agent needs hardware choice (X items) |
| Classes, bookings, waitlist | 1E-4 | |
| POS, inventory, purchasing | 1E-6..1E-8 | |
| Staff attendance, leave, payroll | 1E-9 | |
| Notifications, WhatsApp | 1E-10 | Provider not chosen |
| Workout, nutrition, clinical | 1F-1..1F-3 | Clinical data stays isolated and encrypted |
| Offline sync | 1F-4, 1F-5 | |
| AI scaffolding | 1F-7 | No clinical access |

## 5. Client surfaces (proposed order, from the gap analysis)

1. **Web admin first**, because it exercises every domain. The earlier request for a Bento Grid dashboard (U-09) stays open and belongs here. Arabic RTL and English from the first screen (CAP-X-01), not retrofitted.
2. **Staff app** (check-in, class roll, POS), then **member app**, then the **edge agent** (GymBridge).
3. Not planned until the owner decides: white-label member app per gym; Excel or CSV migration tool; campaigns; self-service trial sign-up; help content. Each changes the plan size.

## 6. Proposed slices and exit gates

| Slice | Content | Exit gate (all by CI evidence unless stated) |
|---|---|---|
| A0 | S-1, S-2, S-5 skeleton, CI job for the app (build, type-check, unit tests) | Run URL and counts; the existing `db-ci` still green |
| A1 | S-3 issuer, S-4, S-8 bootstrap; first real use of `withTenantRetry` | Login to a tenant-scoped call works against a real database; R-05 and F-4 can be reviewed; independent review of the issuer (F-5 application half) |
| A2 | Web admin shell, login, branches, staff, roles (uses built doses) | End-to-end tests including cross-tenant refusal through the API |
| A3 | Persons and files (needs S-7) | Signed URL expiry and checksum verified against real bytes, which the database cannot prove |
| A4 onward | Domain services as their doses are accepted | Per dose |

A slice is not "done" until the owner accepts it; author CI runs are not independent evidence.

## 7. What this plan cannot settle

- Hosting, region, PostgreSQL version (D-6 still open; the Aiven probe used PostgreSQL 18, one provider only).
- Vendor choices: OTP, WhatsApp, payments, object storage, email.
- Sizes and dates: I give none, because nothing has been measured.
- Whether the competitor features not read (pricing, attendance, mobile, staff app, membership pages) change the order.

## 8. Decisions needed from the owner before an application phase starts

| # | Decision | My recommendation (not a decision) |
|---|---|---|
| AP-1 | Authorise application phase A0 (skeleton, no business logic) | Yes, after D-6 names the host |
| AP-2 | Name the production host, region and PostgreSQL version (D-6) | Needed before the issuer secret is placed anywhere |
| AP-3 | Choose OTP, storage and email vendors | Start with ports and fakes so no vendor blocks A0 and A1 |
| AP-4 | White-label member app, migration tool, trial sign-up: in scope for V1, later, or never | Decide before A2, since onboarding shapes S-8 |
| AP-5 | Confirm or change M-22 provisional values | Before A3 |
| AP-6 | Language and market: Arabic RTL first, currency, pricing | Product work needing your input |

## 9. Risks specific to the application layer

| Id | Risk | Note |
|---|---|---|
| AR-1 | The issuer secret is symmetric: whoever holds it can act as any actor of any tenant | Isolate the issuer as its own deployable with its own secret store; rotate with key ids |
| AR-2 | Many app components, one database role | Separation must be enforced by deployment and network, and proved |
| AR-3 | Business modules start using `withTenant` before R-05 and PG-07 close | Open items must be re-read at A1, not assumed |
| AR-4 | Author-only CI evidence taken as acceptance | Keep the label "author's run" until independent review |
| AR-5 | Scope growth from competitor features | Gate every addition on an owner decision (AP-4) |

Open decisions and approvals are unchanged by this document.
