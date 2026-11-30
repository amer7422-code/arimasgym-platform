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
