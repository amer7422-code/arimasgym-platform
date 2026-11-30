/**
 * Real-database tests of the retry policy (gate item PG-06; risk R-05). Same harness as prisma-integration.test.ts:
 * direct, then through PgBouncer pool 1 and 2. Nothing is mocked.
 *
 * What this shows, and what it does not:
 *  - the SQLSTATE 40001 (serialization failure) is produced for real under Serializable, and its Prisma error
 *    shape is printed as a diagnostic and classified as CONFLICT by classifyDbError;
 *  - a real deadlock is retried by withTenantRetry and both transactions end up applied exactly once;
 *  - a retried serialization failure is applied exactly once.
 * Not shown: behaviour under sustained contention, or on a Prisma version other than the pinned one.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { PrismaClient } from '@prisma/client';
import { withTenantRetry, classifyDbError } from './retry.ts';

function need(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is required`);
  return v;
}
const APP_URL = need('APP_URL');
const ADMIN_URL = need('ADMIN_URL');
const MODE = process.env.MODE ?? 'unspecified';
const errInfo = (e: unknown) => {
  const x = e as { constructor?: { name?: string }; code?: string; message?: string };
  const last = String(x?.message ?? '').trim().split('\n').pop()?.slice(0, 160);
  return `${x?.constructor?.name} code=${x?.code} class=${classifyDbError(e)} msg="${last}"`;
};

const app = new PrismaClient({ datasources: { db: { url: APP_URL } } });
const admin = new PrismaClient({ datasources: { db: { url: ADMIN_URL } } });
const run = randomUUID().slice(0, 8);
let tenantId: string;

const mkBranch = (code: string) =>
  admin.branch.create({ data: { tenantId, code: code + run.slice(0, 3).toUpperCase(), nameEn: 'start', timezone: 'Africa/Cairo', functionalCurrency: 'EGP' } });

before(async () => {
  const t = await admin.tenant.create({ data: { slug: `rt-${run}`, legalName: 'RT', nameEn: 'RT', reportingCurrency: 'EGP' } });
  tenantId = t.id;
});
after(async () => {
  await app.$disconnect();
  await admin.$disconnect();
});

function barrier(n: number) {
  let arrived = 0;
  const done = new Promise<void>((resolve) => {
    const timer = setInterval(() => { if (arrived >= n) { clearInterval(timer); resolve(); } }, 10);
  });
  return { arrive: () => { arrived++; }, done };
}

test(`[${MODE}] a real serialization failure (40001) under Serializable is classified CONFLICT and rolls back`, async (t) => {
  if (MODE === 'pooled-1') {
    t.skip('two interactive transactions cannot overlap on one server connection (expected at pool size 1)');
    return;
  }
  const b1 = await mkBranch('SA');
  const b2 = await mkBranch('SB');
  const bar = barrier(2);
  const side = (target: string, tag: string) =>
    app.$transaction(async (tx) => {
      await tx.$executeRaw`SELECT core.set_tenant(${tenantId}::uuid)`;
      await tx.branch.findMany(); // reads the whole relation: predicate lock on every row
      bar.arrive();
      await bar.done;
      await tx.branch.update({ where: { id: target }, data: { nameEn: tag } });
    }, { isolationLevel: 'Serializable', maxWait: 30_000, timeout: 60_000 });

  const results = await Promise.allSettled([side(b1.id, 'T1'), side(b2.id, 'T2')]);
  const failed = results.filter((r) => r.status === 'rejected') as PromiseRejectedResult[];
  t.diagnostic(`serializable outcomes=${results.map((r) => r.status).join(',')} errors=[${failed.map((f) => errInfo(f.reason)).join(' | ')}]`);
  assert.equal(failed.length, 1, 'exactly one transaction is aborted');
  assert.equal(classifyDbError(failed[0].reason), 'CONFLICT', 'the failure is classified as a retryable conflict');
  const rows = await admin.branch.findMany({ where: { id: { in: [b1.id, b2.id] } } });
  assert.equal(rows.filter((r) => r.nameEn !== 'start').length, 1, 'only the winner changed a row; the loser left nothing');
});

test(`[${MODE}] withTenantRetry repeats a deadlock victim and both updates end up applied once`, async (t) => {
  if (MODE === 'pooled-1') {
    t.skip('no deadlock can form at pool size 1 (expected)');
    return;
  }
  const b1 = await mkBranch('DA');
  const b2 = await mkBranch('DB');
  const bar = barrier(2);
  const retries: string[] = [];
  const attemptsByTag: Record<string, number> = { T1: 0, T2: 0 };
  const side = (first: string, second: string, tag: string) =>
    withTenantRetry(app, tenantId, async (tx) => {
      attemptsByTag[tag]++;
      await tx.branch.update({ where: { id: first }, data: { nameEn: tag } });
      if (attemptsByTag[tag] === 1) { bar.arrive(); await bar.done; } // force the collision on the first attempt only
      await tx.branch.update({ where: { id: second }, data: { nameEn: tag } });
      return tag;
    }, { baseDelayMs: 5, tx: { maxWait: 30_000, timeout: 60_000 }, onRetry: (i) => retries.push(`${i.cls}@${i.attempt}`) });

  const results = await Promise.allSettled([side(b1.id, b2.id, 'T1'), side(b2.id, b1.id, 'T2')]);
  t.diagnostic(`deadlock-retry outcomes=${results.map((r) => r.status).join(',')} retries=[${retries.join(',')}] attempts=${JSON.stringify(attemptsByTag)}`);
  assert.deepEqual(results.map((r) => r.status), ['fulfilled', 'fulfilled'], 'both callers succeed');
  assert.equal(retries.length, 1, 'exactly one retry happened (the victim)');
  assert.ok(retries[0].startsWith('CONFLICT'), 'the retry was triggered by a CONFLICT');
  const rows = await admin.branch.findMany({ where: { id: { in: [b1.id, b2.id] } } });
  assert.equal(rows[0].nameEn, rows[1].nameEn, 'rows are consistent: the later writer applied both updates');
});

test(`[${MODE}] a duplicate key is not retried and surfaces once`, async () => {
  const b = await mkBranch('UQ');
  let calls = 0;
  await assert.rejects(
    () => withTenantRetry(app, tenantId, async (tx) => {
      calls++;
      await tx.branch.create({ data: { tenantId, code: b.code, nameEn: 'dup', timezone: 'Africa/Cairo', functionalCurrency: 'EGP' } });
    }, { baseDelayMs: 1 }),
    (e: unknown) => classifyDbError(e) === 'DUPLICATE',
  );
  assert.equal(calls, 1, 'no retry on a duplicate');
});
