# D-6: verification plan for the production PostgreSQL host (documentation only)

> Written 2026-12-03 after the owner chose to settle D-6 before any 1C-6 authorisation (the owner's recommended order: D-6 first, then X/Z/W in the D13 design, then decide when to authorise 1C-6). **Nothing here has been run.** No host has been named yet, so every check below is NOT RUN. This plan authorises no migration, code, 1C-6, 1C-8, 1C-9 or NestJS.

## 1. What the owner must provide (the only blockers)

| Input | Why |
|---|---|
| Hosting choice: a VPS you control, or a named managed service | Decides who can install an extension and how |
| Region | Latency and data-residency record |
| PostgreSQL major version (the CI database is 16; the Aiven probe ran 18.7) | The test must run on the version you will really use |
| Who holds the administrative login for the check | The check needs a role allowed to create an extension on a scratch database |
| Confirmation that a scratch database on that host may be used for the check | Verification must not touch real data |

## 2. What was already shown, and what it does not prove

On one Aiven free-plan service (PostgreSQL 18.7), `btree_gist` 1.8 installed with the provider admin user and the planned overlap (exclusion) constraint behaved as expected. GRANT, SECURITY DEFINER and PgBouncer were not tested. That service was a throwaway probe and is not the production host.

## 3. Checks to run on the named host (scratch database, nothing else)

Each check records: command, host, version, date, result as pasted output. Label LOCAL ONLY or HOST-VERIFIED; never "verified" without the pasted output.

| # | Check | Pass condition |
|---|---|---|
| H-1 | `SHOW server_version;` and `SELECT * FROM pg_available_extensions WHERE name = 'btree_gist';` | Version equals the one named; extension listed as available |
| H-2 | `CREATE EXTENSION btree_gist;` as the role the migrations will use (`app_migrator` or its host equivalent), not only as the provider admin | Succeeds. If only the provider admin can do it, record that and decide who runs the extension step once per environment |
| H-3 | The overlap constraint the 1C-6 plan uses (same shape: tenant, resource, time range, exclusion with `gist`) on a scratch table | A second overlapping row is refused; adjacent ranges allowed; behaviour is the same with a `NULL`-free key |
| H-4 | Roles exist as designed: `app_migrator`, `app_runtime`, `app_relay`, `app_reporting`, `platform_admin`, with the grants the existing migrations expect | The full existing migration set 0001 to 0021 applies on the scratch database |
| H-5 | A SECURITY DEFINER function owned by the migrator role can be created and called by `app_runtime` | Succeeds; `search_path` pinned; no superuser needed |
| H-6 | Same test suite as CI (`db/tests`, 1373 assertions at 58c25cc) run against the host | 0 failed. Any difference from the CI count is explained, not hidden |
| H-7 | Through PgBouncer in the pool modes already used (pool size 1 and 2): the overlap constraint, a transaction using `SET LOCAL` tenant context, and an advisory lock | Same results as direct; no session state leaks between tenants |
| H-8 | Backup and restore keep the extension and the constraint (restore to a second scratch database) | Constraint present and enforcing after restore |

## 4. Outcome rules

- D-6 closes only when H-1 to H-8 are run on the named host with pasted output and all pass. Partial passes are recorded as partial.
- If H-2 fails for the application's migrator role, the fallback options (a one-time administrator step per environment, or a different host) are put to the owner; I do not choose.
- If the host is a managed service whose free plan differs from the plan to be bought, the check is repeated on the paid plan before closure.
- The throwaway Aiven probe stays unrelated to this check. Deleting it remains an owner action.

## 5. Order that follows (owner's stated order, recorded, not started)

1. D-6 as above.
2. X / Z / W reviewed in the context of the D13 design (needed before release is enabled in 1E, not before 1C-6).
3. The owner then decides when to give the separate explicit authorisation for 1C-6.

Still open: X/Z/W, M-22a, c, d, e, f, h, the missing-entitlement policy definition, PG-06, PG-07, R-02, R-04, R-05, F-4, F-5 (application half).
