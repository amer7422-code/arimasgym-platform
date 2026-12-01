# Actor identity: the exact trust boundary (Phase 1C-4 review remediation, item 3)

Status: **F-5 stays OPEN.** Nothing in Phase 1C-4 authenticates the caller. This document states what the database does and does not know.

## What `core.set_actor(uuid)` is

`core.set_actor(p_actor)` stores the given uuid in the transaction-local setting `app.actor_id` (`set_config(..., true)`).
It rejects NULL (SQLSTATE 22023). It accepts **any other uuid**, including one that belongs to no user.
It is the same mechanism as `core.set_tenant()`: a claim made by whoever holds a database connection as `app_runtime`.

**`set_actor` does not authenticate the caller.** It records an assertion. The database cannot tell whether the uuid that was set
belongs to the human or service that is really behind the connection.

Proof in the suite (not a promise): `PM-15a` (any non-null uuid, even one with no user, is accepted), `PM-15b` (a claimed actor without
`person.merge` is refused by the permission check, not by authentication), `PM-15c` (**KNOWN LIMIT F-5**: one database session acted as three
different holders in turn and completed a merge), `PM-15d` (the claim is transaction-local and does not leak across pooled connections).

## What the database DOES enforce, given the claimed actor

For every merge and unmerge step (`core.require_person_merge_actor`, called by each function):

1. a tenant context is set (otherwise 42501);
2. the actor named in the call equals the session actor (a column cannot name someone else; `PM-08z`, `PM-11h`);
3. the actor is an ACTIVE staff user of that tenant;
4. the actor holds `person.merge` over the **whole tenant** (a branch-scoped assignment is not enough) and inside the tenant permission ceiling;
5. **three pairwise distinct identities** for proposer, approver and executor, enforced twice: in the functions/guard trigger and in named CHECK
   constraints (`person_merge_ops_sod_*`, `person_unmerge_ops_sod_*`), tests `PM-02k/l/m`, `PM-11a` to `PM-11r`;
6. the approval is bound to a fingerprint of exactly what was approved; a material change invalidates it (`PM-12a`, `PM-12g`);
7. the rows are append-only: the identities that did each step are recorded and cannot be edited (`PM-12h` to `PM-12m`).

These checks bind **the identities that were claimed**. They make "one claimed identity does everything" impossible. They do not make
"one real person claims three identities" impossible, because the database cannot distinguish the two.

## The trust boundary, stated precisely

| Layer | Trusted to | Not guaranteed by the database |
|---|---|---|
| Application / API (NestJS) | authenticate the real caller (session, token, MFA) and call `set_tenant` and `set_actor` with the identity it verified, once per transaction, from the verified session and never from request input | that the application did so |
| Database role `app_runtime` | execute the functions; it can read and insert operation rows; it cannot change what was approved (PM-12h/i/j) | that the uuid passed to `set_actor` belongs to the connection's real user |
| Anyone able to open a connection as `app_runtime` (including a compromised application process or credential) | nothing | such a party can claim any user id, including three different ones in a row (PM-15c) |

So the separation of duties is **as strong as the application's authentication plus the secrecy of the `app_runtime` credential**. It is a strong
control against mistakes and against a single account misusing its own authority; it is not a control against someone who can run SQL as `app_runtime`.

## What closing F-5 requires (not done; needs separate authorization)

F-5 can be closed only with **independent evidence** of both:

1. **Trusted session identity.** The actor must come from something the database can verify and the caller cannot forge, for example a signed
   short-lived assertion (verified in the database against a stored key, with expiry and tenant binding), or a per-user database credential mapped
   to a user row. `set_actor` would then either verify that assertion or stop being callable by `app_runtime`.
2. **Audit enforcement.** Each privileged step writes an audit row from inside the same transaction that names the verified identity and cannot be
   suppressed by the caller, with tests showing a forged or replayed assertion is refused and leaves a trace.

Until both exist and are tested by someone other than the author, the status line for F-5 is: **OPEN. Actor identity is an unauthenticated claim.**

## What this remediation did NOT change

* `set_actor` is unchanged and still unauthenticated. No check was weakened, bypassed or removed; the unmerge path was made **stricter**
  (it previously needed one person with `person.merge`).
* No claim in any document or test says the database authenticates the actor. `PM-15c` fails the suite if the known limit silently disappears
  or changes meaning, so the limit cannot be forgotten.
* No new permission code exists; `person.merge` (SENSITIVE) is the only person permission, is granted to no system role, and stays under the
  tenant permission ceiling (`PM-11t`, `PM-11u`, `PM-11v`).
