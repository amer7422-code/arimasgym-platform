/** Unit tests of the error classification and retry decisions (mocked client; no database). */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { classifyDbError, withTenantRetry } from './retry.ts';

const T = '11111111-1111-4111-8111-111111111111';
const err = (code: string | undefined, message: string) => Object.assign(new Error(message), { code });

test('classification: conflicts', () => {
  assert.equal(classifyDbError(err(undefined, 'Invalid `prisma.x.update()` ... ERROR: deadlock detected ... 40P01')), 'CONFLICT');
  assert.equal(classifyDbError(err('P2034', 'Transaction failed due to a write conflict or a deadlock')), 'CONFLICT');
  assert.equal(classifyDbError(err(undefined, 'ERROR: could not serialize access due to concurrent update (40001)')), 'CONFLICT');
});

test('classification: unknown outcome, duplicate, constraint, other', () => {
  assert.equal(classifyDbError(err('P1017', 'Server has closed the connection.')), 'UNKNOWN_OUTCOME');
  assert.equal(classifyDbError(err('P2028', 'Transaction API error: timeout')), 'UNKNOWN_OUTCOME');
  assert.equal(classifyDbError(err(undefined, "Can't reach database server at 127.0.0.1:5432")), 'UNKNOWN_OUTCOME');
  assert.equal(classifyDbError(err('P2002', 'Unique constraint failed')), 'DUPLICATE');
  assert.equal(classifyDbError(err('P2003', 'Foreign key constraint failed')), 'CONSTRAINT');
  assert.equal(classifyDbError(err(undefined, 'new row violates row-level security policy')), 'CONSTRAINT');
  assert.equal(classifyDbError(new Error('boom')), 'OTHER');
  assert.equal(classifyDbError(null), 'OTHER');
});

function fakeClient(failures: unknown[]) {
  let calls = 0;
  const tx = { $executeRaw: async () => 1 };
  return {
    get calls() { return calls; },
    $transaction: async <R>(fn: (t: typeof tx) => Promise<R>) => {
      calls++;
      const f = failures.shift();
      if (f) throw f;
      return fn(tx);
    },
  };
}

test('conflict is retried and then succeeds', async () => {
  const c = fakeClient([err('P2034', 'x'), err(undefined, 'deadlock detected 40P01')]);
  const seen: string[] = [];
  const r = await withTenantRetry(c, T, async () => 'ok', { baseDelayMs: 1, onRetry: (i) => seen.push(i.cls) });
  assert.equal(r, 'ok');
  assert.equal(c.calls, 3);
  assert.deepEqual(seen, ['CONFLICT', 'CONFLICT']);
});

test('conflict gives up after the attempt budget and throws the last error', async () => {
  const c = fakeClient([err('P2034', 'a'), err('P2034', 'b'), err('P2034', 'c')]);
  await assert.rejects(() => withTenantRetry(c, T, async () => 1, { attempts: 3, baseDelayMs: 1 }), /c/);
  assert.equal(c.calls, 3);
});

test('unknown outcome is NOT retried by default, only when the caller declares idempotency', async () => {
  const a = fakeClient([err('P1017', 'Server has closed the connection.')]);
  await assert.rejects(() => withTenantRetry(a, T, async () => 1, { baseDelayMs: 1 }));
  assert.equal(a.calls, 1);
  const b = fakeClient([err('P1017', 'Server has closed the connection.')]);
  assert.equal(await withTenantRetry(b, T, async () => 7, { baseDelayMs: 1, idempotent: true }), 7);
  assert.equal(b.calls, 2);
});

test('duplicate, constraint and other errors are never retried', async () => {
  for (const e of [err('P2002', 'dup'), err('P2003', 'fk'), new Error('boom')]) {
    const c = fakeClient([e]);
    await assert.rejects(() => withTenantRetry(c, T, async () => 1, { baseDelayMs: 1, idempotent: true }));
    assert.equal(c.calls, 1);
  }
});

test('a bad tenant id is rejected before any transaction', async () => {
  const c = fakeClient([]);
  await assert.rejects(() => withTenantRetry(c, 'nope', async () => 1), /UUID/);
  assert.equal(c.calls, 0);
});
