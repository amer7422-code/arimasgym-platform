# Phase 1C-6 classification: Addendum 1 (corrections after the owner-side review of 20:29)

> **Documentation only.** No migration, SQL, test, Prisma or code; **0021 is not authorised.** This addendum corrects four points of `PHASE-1C-6-CLASSIFICATION.md` and `docs/ops/DEFERRED-FEATURES-REGISTER.md`; where it differs from them, **the addendum governs**. The two files are otherwise unchanged and **not yet approved as final**. D-6, D-16, D-17 and D-18 stay open; listing them here approves nothing.

## A1. Capacity (classification item 17): the earlier entry was inconsistent

**Error:** item 17 classified capacity as Future Extension (nothing built now) but also said "keep a positive integer column now". Those two cannot both hold.

**What the documents show (F):** capacity enforcement is D13 work (CAP-D13-03 and 1E-4, both 1E). **No Phase 1A document requires a capacity column on the D24 Resource.** The column came from the first plan, and D-3 (descriptive only) was agreed in the Revision 1 review, which the owner accepted only as a clarification, not as design approval.

**Corrected classification:** the capacity **column** is an **Open Policy Decision** (new item 17a), not a Foundation and not a Future Extension.
- Capacity **enforcement** and booking-time capacity checks: **Deferred Feature**, owned by D13 (1E), unchanged.
- The **column**: **not part of the minimal definition of a resource** unless the owner shows a requirement. The agent's recommendation, which is not an approval: leave it out of 0021; a nullable column can be added later by an additive migration without touching holds or the exclusion constraint.
- If the owner wants it now, the correct class is **Foundation**, with the statement that it guarantees nothing and no constraint uses it.
- **Consequence for the final plan:** its section 3 lists `capacity` for `core.resources`. That line is **not adopted** until the owner decides. Nothing else in the plan changes.

## A2. DF-04 (non-bookable grouping): conditional on D-16, not an independent deferred feature

| D-16 outcome | Effect on DF-04 |
|---|---|
| A (every parent operational, ancestors must be ACTIVE) | DF-04 stays a deferred feature: a non-bookable grouping needs extra behaviour later (a flag). Option A is not weakened now |
| B (every parent organisational) | DF-04 **disappears as a separate feature**: the parent is already organisational and never gates a child |
| C (explicit parent attribute) | DF-04 is **part of C** and is decided with it, not later |

Until the owner rules, DF-04 is **conditional on D-16** and is not scheduled.

## A3. Classification item 7: neutral wording

The wording "the owner rejected a blanket rule" is replaced by the record that is safe to rely on:

> **No ancestor behaviour has been adopted; D-16 remains open pending the owner's decision.**

(The earlier wording summarised the owner's instruction of 20:11 that the rule "ancestor status never affects hold creation" must not be adopted as a blanket rule. The addendum keeps only the neutral statement.)

## A4. Hold release: the authorisation gap between D13 and D24

**Fact (F, by design):** the planned release function is granted to `app_runtime`. D24 does not know which session owns a hold (DF-08). So **any verified runtime session whose actor holds the release permission in the hold's branch could call it directly for a hold that D13 never associated with that actor's session.** D13's check, done in application code, is not a security boundary against a defective or compromised caller. The final plan states the pre-D13 limit (section 12); this addendum records the contract needed to close it.

**Contract between D13 and D24 (proposed, adopted by no one yet):**
1. The D24 release function is **not a public interface**: it is called only through the D13 release workflow, and no other module may call it.
2. D24 guarantees: tenant, verified actor, branch permission, state ACTIVE to RELEASED once, audit in the same transaction. D24 does **not** guarantee session ownership.
3. D13 (1E) guarantees: the hold belongs to the session being released, the actor may act on that session, then calls the D24 function.
4. Because (1) and (3) are enforced only by application code today, a database-level enforcement option must be chosen before release is enabled in a real environment. **Options, none adopted:**
   - **X:** a D13-owned definer wrapper becomes the only grantee of the D24 function (`EXECUTE` revoked from `app_runtime`). This needs an **eighth definer exception** and the owner's approval.
   - **Z:** an opaque owner reference on the hold that the D24 function checks. This **reopens** the Revision 1 decision that D24 holds no owner.
   - **W:** accept the application-level check as the guard. Weakest; recorded only so it is a conscious choice. **Security warning (owner-side review, 20:39): W is not equivalent to X or Z.** The release function is executable by `app_runtime`, so a call made outside the D13 path can bypass D13's check that the hold belongs to the session. If W is chosen, the owner must (a) record **acceptance of this risk** in writing, and (b) document the **access limits** that stop other components from calling the function directly. Observation (F): the database has one runtime role, `app_runtime`, used by the whole application, so the database cannot tell components apart; limits of that kind would have to be enforced outside the database, and none exists or is planned. **If such limits cannot be enforced, release must not be enabled in a real environment under W.**

**Acceptance tests (belong to 1E, cannot be proved in 1C-6):**
- **T1:** a direct call of the D24 release function by a runtime session for a hold **not associated** with that actor's session is rejected (for options X and Z).
- **T2:** the D13 path releases only a hold associated with the session being released.
- **T3:** a hold of another tenant or another branch cannot be released by either path (already planned in 1C-6 as RR tests).

**Gate:** release operations are **not enabled in a real environment** until F-5 (application half) is closed **and** the D13/D24 contract is accepted with one of X, Z or W chosen by the owner and T1 to T3 passing where applicable. DF-08 is amended accordingly.

## Amendments to the register and classification

| Item | Change |
|---|---|
| Classification 7 | Wording per A3 |
| Classification 17 | Split: enforcement = Deferred Feature (D13); column = Open Policy Decision 17a (A1) |
| DF-04 | Conditional on D-16 (A2) |
| DF-08 | Adds the gate and the contract of A4 |
| New open decision | **17a** capacity column (needs the owner) |
| New open decision | **D13/D24 enforcement option X, Z or W** (needs the owner before 1E release is enabled; **not** needed before 0021) |

## Still open, unchanged

D-6, D-16, D-17, D-18; PG-06, PG-07, R-02, R-04, R-05, F-4, F-5 (application half). Person merge/unmerge not production-enabled. Independent review of 1C-5b not evidenced. No 0021.
