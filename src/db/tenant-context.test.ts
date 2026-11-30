import { test } from 'node:test';
import assert from 'node:assert/strict';
import { withTenant, TenantContextError, type TenantClient, type TenantTx } from './tenant-context.ts';

const A = '00000000-0000-7000-8000-00000000000a';

function fakeClient() {
  const log: string[] = [];
  const tx: TenantTx = {
    async $executeRaw(strings, ...values) {
      log.push('exec:' + strings.join('?') + '|' + values.join(','));
      return 1;
    },
  };
  const client: TenantClient<TenantTx> = {
    async $transaction(fn) {
      log.push('begin');
      try {
        const r = await fn(tx);
        log.push('commit');
        return r;
      } catch (e) {
        log.push('rollback');
        throw e;
      }
    },
  };
  return { client, log };
}

test('sets the tenant as the first statement, inside the transaction, before user work', async () => {
  const { client, log } = fakeClient();
  const out = await withTenant(client, A, async () => {
    log.push('work');
    return 42;
  });
  assert.equal(out, 42);
  assert.deepEqual(log, ['begin', 'exec:SELECT core.set_tenant(?::uuid)|' + A, 'work', 'commit']);
});

test('rejects a non-UUID tenant id without opening a transaction', async () => {
  const { client, log } = fakeClient();
  await assert.rejects(() => withTenant(client, "x'; DROP TABLE core.tenants;--", async () => 1), TenantContextError);
  await assert.rejects(() => withTenant(client, '', async () => 1), TenantContextError);
  assert.deepEqual(log, []);
});

test('propagates errors and rolls back', async () => {
  const { client, log } = fakeClient();
  await assert.rejects(() => withTenant(client, A, async () => { throw new Error('boom'); }), /boom/);
  assert.equal(log[log.length - 1], 'rollback');
});

test('passes the tenant id as a bound parameter, never concatenated into SQL', async () => {
  const { client, log } = fakeClient();
  await withTenant(client, A, async () => 0);
  assert.ok(!log[1].includes(A + '::uuid)'), 'tenant id must not be part of the SQL text');
});
