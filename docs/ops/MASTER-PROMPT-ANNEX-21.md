# Master System Prompt, Annex 21: Future-proof architecture and controlled extensibility

> **Status: recorded from the owner's message of 2026-12-02 20:18. Documentation only; no implementation authorised.** The Master System Prompt itself is not stored in this repository, so this file is the repository's copy of the annex. The owner's message recommends adopting it as a permanent part of the Master System Prompt; **this file does not itself change any phase decision, any migration or any open item.**

## Two levels of reference

1. **Master System Prompt:** permanent rules for product, engineering, security and quality.
2. **Repository Execution State:** what is actually done, what is open, and what the current round allows. In this repository: `docs/PROJECT-LOG.md`, `docs/phase-1b/ACCEPTANCE-GATE.md` and the phase documents under `docs/phase-1c/`.

The original instruction "BEGIN PHASE 1A ONLY" (section 20 of the Master System Prompt) must **not** be sent again: the repository is past 1A and 1B and through 1C-5/1C-5b; 1C-6 is in pre-execution planning. The original phase order is a roadmap, not permission to repeat or overwrite completed work (21.7).

## Layers of evolution

Foundation (identity, tenants, branches, permissions, isolation, audit, transactions, finance, time and currency) -> Core Business (memberships, bookings, resources, customers, sales, attendance, staff and accounting) -> Extensibility (event contracts, feature flags, module entitlements, provider adapters, versioned APIs) -> Advanced Modules (physiotherapy, loyalty, stores, maintenance, AI, apps, devices and edge) -> Scale and SaaS evolution (white-label, franchise, advanced reporting, multi-region, service extraction only with a measured justification).

## 21.1 Foundational design versus future implementation

Every feature is classified as one of: **FOUNDATIONAL NOW** (hard or expensive to retrofit: security boundaries, data ownership, contracts, constraints, infrastructure); **IMPLEMENT LATER** (belongs to a later approved phase); **OPTIONAL / CONDITIONAL** (only with documented business demand, operational evidence or technical necessity). Do not implement future features during foundation work, and do not make foundation decisions that prevent their safe implementation.

## 21.2 Future compatibility requirements

For each foundational design, document: current responsibility; future capabilities it must support; stable contracts and extension points; dependencies; security and authorisation implications; data migration implications; backward compatibility; conditions that would justify future implementation. Compatibility is shown by architecture and contracts, not by claims.

## 21.3 Extensibility standards

Stable domain interfaces; versioned API and event contracts; domain-owned data; explicit module boundaries; provider adapters; hardware abstraction interfaces; feature flags and tenant entitlements; configuration-driven policies where justified; transactional outbox and inbox; idempotent workflows; auditable state transitions; expandable permission scopes; backward-compatible schema evolution. Avoid speculative abstractions and generic frameworks.

## 21.4 Deferred Feature Register

Keep a register with: feature identifier; business capability; owning domain; required foundation; dependencies; security classification; financial impact; data model implications; planned phase; activation conditions; acceptance criteria. A deferred feature is never marked implemented because its foundation exists. **No register exists in the repository yet; creating it is a separate step that needs the owner's instruction.**

## 21.5 Database evolution and compatibility

Document the requirement; identify the owning domain; assess existing data and dependencies; assess tenant isolation and permissions; assess financial and audit consequences; define migration and rollback or recovery; define backward compatibility; define tests; **obtain explicit authorisation**; implement within the approved scope. Never modify historical migrations. Prefer additive migrations and expand-and-contract for changes that affect running versions. Preserve historical and immutable financial and audit records.

## 21.6 Avoid premature complexity

No microservices, event sourcing everywhere, generic plugin engines, extra abstraction layers or speculative tables without a documented requirement. Choose the simplest design that preserves the approved extension requirements.

## 21.7 Phase readiness and authorisation

Before a phase: verify the actual repository state; read the current plan and decision log; identify completed and incomplete dependencies and open blockers; confirm the scope matches the repository; produce a pre-execution plan when decisions remain; obtain explicit owner authorisation. Never restart an earlier phase because an older prompt lists it first.

## 21.8 Future-proofing acceptance gate

A foundational deliverable is acceptable only when current requirements are met; extension points are documented; no future capability is claimed as implemented; domain ownership is unambiguous; security boundaries are enforceable; existing contracts are stable; migration consequences are documented; deferred features have activation conditions.

## What it means for the current state (from the owner's message)

No return to Phase 1A and no restart of 1B. The repository state is kept. The review of the 1C-6 plan continues under the latest decisions, with **D-6 open** until the production PostgreSQL host is decided and `btree_gist` is verified there. After 1C-6 is approved, implemented and tested, the next step follows the real dependency map, not necessarily the original phase order, with any reordering documented.

## Limits of this record

- It adds no requirement to the 1C-6 final plan. Whether 1C-6 items should be classified under 21.1 and entered in a Deferred Feature Register (for example `supersedes_hold_id`, booking window, equipment, closures) is **not decided**; the agent will do it only on the owner's instruction.
- The owner's open questions are unchanged: **D-16**, **D-6 (production host)**, and the new D-17 and D-18 of the final plan. 0021 remains not allowed.
