/** Unit tests of the assertion issuer (no database). The database side is tested by db/tests/53_actor_assertion.sql and db/ci/actor_assertion_interop.sh. */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { mintActorAssertion, MAX_ASSERTION_TTL_SECONDS } from './actor-assertion.ts';

const T = '00000000-0000-7000-8000-00000000000a';
const A = '00000000-0000-7000-8000-0000000f0a21';
const J = '00000000-0000-7000-8000-0000000aaaa1';
const key = { kid: 'k1', secret: Buffer.alloc(32, 0xab) };
const NOW = new Date('2026-12-01T21:00:00Z');

test('shape: two url-safe parts, the signature is HMAC-SHA256 over the payload text exactly as sent', () => {
  const token = mintActorAssertion(key, { tenantId: T, actorId: A, jti: J, now: NOW });
  assert.match(token, /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$/);
  const [payload, sig] = token.split('.');
  assert.equal(sig, createHmac('sha256', key.secret).update(payload!, 'utf8').digest('base64url'));
  const claims = JSON.parse(Buffer.from(payload!, 'base64url').toString('utf8'));
  const iat = Math.floor(NOW.getTime() / 1000);
  assert.deepEqual(claims, { v: 1, kid: 'k1', t: T, a: A, j: J, iat, exp: iat + 60 });
});

test('every assertion gets its own one-time id unless a test fixes it', () => {
  const a = mintActorAssertion(key, { tenantId: T, actorId: A });
  const b = mintActorAssertion(key, { tenantId: T, actorId: A });
  assert.notEqual(a, b);
});

test('the signature changes when any claim or the secret changes', () => {
  const base = mintActorAssertion(key, { tenantId: T, actorId: A, jti: J, now: NOW });
  const other = mintActorAssertion(key, { tenantId: T, actorId: '00000000-0000-7000-8000-0000000f0a22', jti: J, now: NOW });
  const otherKey = mintActorAssertion({ kid: 'k1', secret: Buffer.alloc(32, 0xcd) }, { tenantId: T, actorId: A, jti: J, now: NOW });
  assert.notEqual(base.split('.')[1], other.split('.')[1]);
  assert.notEqual(base.split('.')[1], otherKey.split('.')[1]);
});

test('refuses to sign what the database would refuse: ttl, ids, key', () => {
  assert.throws(() => mintActorAssertion(key, { tenantId: T, actorId: A, ttlSeconds: MAX_ASSERTION_TTL_SECONDS + 1 }), RangeError);
  assert.throws(() => mintActorAssertion(key, { tenantId: T, actorId: A, ttlSeconds: 0 }), RangeError);
  assert.throws(() => mintActorAssertion(key, { tenantId: T, actorId: A, ttlSeconds: 1.5 }), RangeError);
  assert.throws(() => mintActorAssertion(key, { tenantId: 'not-a-uuid', actorId: A }), RangeError);
  assert.throws(() => mintActorAssertion(key, { tenantId: T, actorId: A.toUpperCase() }), RangeError);
  assert.throws(() => mintActorAssertion(key, { tenantId: T, actorId: A, jti: 'x' }), RangeError);
  assert.throws(() => mintActorAssertion({ kid: 'k1', secret: Buffer.alloc(31) }, { tenantId: T, actorId: A }), RangeError);
  assert.throws(() => mintActorAssertion({ kid: 'bad kid', secret: key.secret }, { tenantId: T, actorId: A }), RangeError);
});
