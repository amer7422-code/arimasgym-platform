# Actor identity: the exact trust boundary (F-5 dose, migration 0017)

Status: **F-5 stays OPEN.** This dose delivers the *database half* of F-5 (a verified actor identity and audit rows the caller cannot suppress).
It is delivered for independent review, not accepted. The issuer that authenticates real people (NestJS session, MFA) does not exist yet, and the
application-layer half of F-5 (blocking a SUSPENDED tenant, entitlement limits, role and plan-change auditing) is untouched.
`person.merge` and unmerge stay **not enabled for production** until F-5 is closed with independent evidence.

## What changed, in one paragraph

Before 0017, `core.set_actor(uuid)` stored any uuid the caller gave it. One database session could be three different people in a row (the old
test `PM-15c`). Now `core.set_actor` does not exist. The actor of a transaction is the actor named by a **signed, short-lived, one-time assertion**
that the database verifies against a key the application role cannot read. `core.current_actor_id()` keeps its signature and its grant, but it now
re-verifies the assertion on every call; the old setting `app.actor_id` is read by nothing.

## The assertion

`token = base64url(payload JSON) + "." + base64url(HMAC-SHA256(secret of kid, the payload text exactly as sent))`

`payload = {"v":1,"kid":..,"t":tenant uuid,"a":actor uuid,"j":one-time id,"iat":epoch seconds,"exp":epoch seconds}`

| Rule | Where it is enforced | Tests |
|---|---|---|
| Signature must verify with an ACTIVE key (a RETIRED key verifies nothing) | `core.verify_actor_assertion` | AA-03a to AA-03d, AA-09 |
| Bound to one tenant; refused in any other tenant context | `core.verify_actor_assertion`, `core.verified_actor` | AA-03e, AA-05d, AA-05e |
| Life of at most 300 s whatever is signed; 30 s clock skew tolerated | `core.verify_actor_assertion` | AA-03f to AA-03j, AA-10a |
| One-time id: usable in one transaction only (a rolled-back transaction spends nothing) | `core.actor_assertion_uses`, `core.assume_actor` | AA-04a to AA-04f |
| Malformed input never raises, never yields an actor, leaves a trace | `core.verify_actor_assertion` | AA-03k to AA-03u |
| A refusal also ends an assumption already in force (fail closed) | `core.assume_actor` | AA-03v |
| Writing the setting by hand (a valid or forged token, skipping `assume_actor`) yields no actor | `core.verified_actor` requires the one-time id registered by THIS transaction | AA-05a, AA-05b, AA-05f |
| The old claim `app.actor_id` is dead | nothing reads it | AA-08e |
| The runtime role cannot read keys or spent ids, cannot write the trace, cannot call the internal functions | privileges, RLS | AA-06, AA-11 |

The TypeScript issuer (`src/security/actor-assertion.ts`) and the database verifier are two independent implementations. They are proved to agree by
`db/ci/actor_assertion_interop.sh` (Node mints, the database accepts or refuses), and the HMAC itself is checked against the RFC 4231 vectors (AA-01).

## Audit enforcement

* `AFTER INSERT OR UPDATE` triggers on `core.person_merge_operations` and `core.person_unmerge_operations` write one `security.<operation>.<status>`
  row to `core.audit_log` for every step. The row names the **verified** actor of that step and the one-time id of the assertion that carried it.
  Because it is a trigger on the table, writing the operation row directly instead of calling the function still audits (AA-07k).
* A `BEFORE INSERT` trigger on `core.audit_log` refuses any `security.*` action unless `current_user = 'app_migrator'`, which only the definer
  functions are. `app_runtime` and `platform_admin` cannot forge such a row (AA-07g, AA-07h, AA-07j). Every other audit action is unchanged (AA-07i).
* The runtime role does not own the tables, so it cannot disable or drop these triggers (AA-07l, AA-07m).
* Every acceptance and refusal of an assertion is written to `core.actor_assertion_events` (append-only, readable by its own tenant) and, for
  refusals, to the server log with `RAISE LOG`.

## What this does NOT give you (read before trusting it)

1. **The key is symmetric.** Whoever holds the signing secret can mint an assertion for any actor of any tenant. The issuer service is therefore
   the new root of trust. If it or its secret is compromised, the database cannot tell. A compromised `app_runtime` credential alone can no longer
   claim an identity, but the issuer secret can.
2. **A captured, unused assertion is usable once**, by whoever holds it, until it expires (300 s at most, 60 s by default). It is a bearer token.
3. **A refusal trace row is lost if the caller rolls back its transaction** (`AA-10c`, `AA-10d`, a KNOWN LIMIT test). The server log line survives.
   Rows for assertions whose transaction commits are kept.
4. **Three assertions prove three identities that the issuer authenticated, not three humans.** If the issuer lets one person obtain assertions for
   three accounts, the database cannot know. The pairwise-distinct-identity rule (PM-02k/l/m, PM-11) binds identities, not people.
5. **Tenant context is still a claim.** `core.set_tenant()` is unchanged and still an unauthenticated claim by whoever holds `app_runtime`. An
   assertion is bound to a tenant, so the claim must match the assertion, but the database does not verify that the connection may use that tenant.
6. **Expiry is judged at the start of the transaction** (`now()`), so a long transaction can outlive the assertion that opened it (`AA-10b`, a KNOWN
   LIMIT test). The 300 s cap and `idle_in_transaction_session_timeout` bound this.
7. **The issuer does not exist yet.** Nothing in this repository authenticates a real person. `src/security/actor-assertion.ts` only signs what its
   caller passes; the caller must pass the actor from a verified session, never from request input.
8. **Expired rows in `core.actor_assertion_uses` are not purged.** A purge job is a runbook follow-up (they cannot be replayed once expired, so this
   is housekeeping, not security).
9. **Key rotation is by status** (ACTIVE and RETIRED) through `db/ops/actor_assertion_keys.sql`; the secret is read from an environment variable and
   is never in git, on a command line, or in output.
10. **First SECURITY DEFINER functions in this schema.** Six exist (`verify_actor_assertion`, `record_actor_assertion_event`, `assume_actor`,
    `verified_actor`, `current_actor_id`, `person_operation_audit`), all owned by `app_migrator`, with `search_path = pg_catalog, pg_temp`, no dynamic
    SQL, and EXECUTE revoked from PUBLIC. The structural tests `S05` and `AA-11` pin this exact set; adding one is a security decision.

## The trust boundary, stated precisely

| Layer | Trusted to | Not guaranteed by the database |
|---|---|---|
| Identity issuer (not built) | authenticate the real caller (session, MFA), sign an assertion for the verified actor and tenant, hold the secret | that it did |
| Application / API (NestJS) | call `set_tenant` for the tenant of the verified session and `assume_actor` with the assertion it was given, once per transaction | that it called them |
| Database role `app_runtime` | execute the workflow functions; present assertions | that a presented assertion was obtained legitimately; it cannot make one |
| Anyone who can run SQL as `app_runtime` only | nothing | can claim a tenant; cannot become an actor without a valid assertion |
| Anyone who holds the issuer secret | nothing | can become any actor of any tenant |

## Evidence status

Local run on a throwaway PostgreSQL 16 (**LOCAL ONLY, not CI evidence**): see the F-5 section of `docs/phase-1b/ACCEPTANCE-GATE.md` for the counts
and for the CI run once it exists. F-5 can be closed only with independent evidence (someone other than the author) of both the trusted identity
and the audit enforcement, and with the issuer and the application-layer half built or explicitly re-scoped by the owner.

## Test changes that were deliberate security-model changes

* `S05` ("no SECURITY DEFINER functions in core") now pins the exact set of six, with owner and `search_path` checked (`S05b`).
* `PM-09l` keeps its meaning for the person workflow functions (none are definer) and excludes `person_operation_audit`; `AA-11` pins the rest.
* `PM-15c` (the KNOWN LIMIT "one session acted as three holders") is **replaced** by `PM-15c-1/2/3` and `AA-08`: one session needs three signed
  assertions, one actor cannot fill two roles, a forged or never-assumed assertion gives no identity, a reused one is refused.
* `S03` allowlists `actor_assertion_keys` (a platform table without `tenant_id`); `S02` is satisfied by a `tenant_isolation` policy on the other two.
