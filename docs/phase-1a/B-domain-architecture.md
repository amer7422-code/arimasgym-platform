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
