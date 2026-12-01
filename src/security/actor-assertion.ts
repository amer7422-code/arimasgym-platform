/**
 * Issuer side of the actor assertion (follow-up F-5, migration 0017).
 *
 * An assertion says "in tenant T, the verified actor is A, until time E". The database verifies it (core.assume_actor) against a key it holds
 * and the application role cannot read. This module only MINTS assertions. It must run in the identity issuer, the one component that has
 * authenticated the real person (session, token, MFA) and that is allowed to hold the signing secret.
 *
 * What this is not: it does not authenticate anyone. It signs what the caller tells it. The caller must pass the actor it has verified from
 * the real session, never a value taken from request input. Whoever holds the secret can mint an assertion for any actor of any tenant.
 *
 * Format (must match core.verify_actor_assertion):
 *   token   = base64url(payload JSON) + "." + base64url(HMAC-SHA256(secret, the payload text exactly as sent))
 *   payload = {"v":1,"kid":..,"t":tenant,"a":actor,"j":one-time id,"iat":epoch seconds,"exp":epoch seconds}
 */
import { createHmac, randomUUID } from 'node:crypto';

export const MAX_ASSERTION_TTL_SECONDS = 300;
export const DEFAULT_ASSERTION_TTL_SECONDS = 60;
export const MIN_SECRET_BYTES = 32;

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const KID_RE = /^[A-Za-z0-9_-]{1,32}$/;

export type ActorAssertionKey = { readonly kid: string; readonly secret: Buffer };

export type ActorAssertionInput = {
  /** The tenant the verified session belongs to. The assertion is refused by the database in any other tenant context. */
  readonly tenantId: string;
  /** The user id the issuer has verified. Never copy this from request input. */
  readonly actorId: string;
  /** Seconds the assertion may be used for; 1 to 300 (the database refuses a longer life whatever is signed). Default 60. */
  readonly ttlSeconds?: number;
  /** Test hook: the issue time. */
  readonly now?: Date;
  /** Test hook: the one-time id. Production callers leave it out so every assertion gets a fresh one. */
  readonly jti?: string;
};

export function mintActorAssertion(key: ActorAssertionKey, input: ActorAssertionInput): string {
  if (!KID_RE.test(key.kid)) throw new RangeError('key id must match [A-Za-z0-9_-]{1,32}');
  if (key.secret.length < MIN_SECRET_BYTES) throw new RangeError(`the signing secret must be at least ${MIN_SECRET_BYTES} bytes`);
  if (!UUID_RE.test(input.tenantId)) throw new RangeError('tenantId must be a lower-case uuid');
  if (!UUID_RE.test(input.actorId)) throw new RangeError('actorId must be a lower-case uuid');
  const jti = input.jti ?? randomUUID();
  if (!UUID_RE.test(jti)) throw new RangeError('jti must be a lower-case uuid');
  const ttl = input.ttlSeconds ?? DEFAULT_ASSERTION_TTL_SECONDS;
  if (!Number.isInteger(ttl) || ttl < 1 || ttl > MAX_ASSERTION_TTL_SECONDS) {
    throw new RangeError(`ttlSeconds must be an integer from 1 to ${MAX_ASSERTION_TTL_SECONDS}`);
  }
  const iat = Math.floor((input.now ?? new Date()).getTime() / 1000);
  const payload = Buffer.from(JSON.stringify({ v: 1, kid: key.kid, t: input.tenantId, a: input.actorId, j: jti, iat, exp: iat + ttl }), 'utf8').toString('base64url');
  const signature = createHmac('sha256', key.secret).update(payload, 'utf8').digest('base64url');
  return `${payload}.${signature}`;
}
