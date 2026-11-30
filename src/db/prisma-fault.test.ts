/**
 * Connection-loss tests with real fault injection (gate item PG-07).
 * The faults are produced by db/ci/fault.sh: PgBouncer PAUSE/RESUME, PgBouncer kill -9 + restart, PostgreSQL container restart.
 * Each test keeps ONE long-lived PrismaClient across the fault, because the requirement is "reconnects without restarting the app".
 *
 * Not covered (and recorded as such in the gate): a network drop exactly during COMMIT. It cannot be timed reliably in CI.
 */
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { PrismaClient } from '@prisma/client';
import { withTenant } from './tenant-context.ts';

const run_ = promisify(execFile);
function need(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is required`);
  return v;
}
const APP_URL = need('APP_URL');
const ADMIN_URL = need('ADMIN_URL');
const FAULT = need('FAULT_SCRIPT');
const MODE = process.env.MODE ?? 'unspecified';
const POOLED = MODE.startsWith('pooled');
const LONG = { maxWait: 60_000, timeout: 120_000 };
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const emptyish = (v: string | null | undefined) => v === null || v === undefined || v === '';
const errInfo = (e: unknown) => {
  const x = e as { constructor?: { name?: string }; code?: string; message?: string };
  const last = String(x?.message ?? '').trim().split('\n').pop()?.slice(0, 140);
  return `${x?.constructor?.name} code=${x?.code} msg="${last}"`;
};
const fault = async (action: string) => (await run_('bash', [FAULT, action], { timeout: 180_000, env: process.env })).stdout.trim();

async function recover<T>(fn: () => Promise<T>, limitMs = 90_000) {
  const t0 = Date.now();
  let attempts = 0;
  let lastError = '';
  for (;;) {
    try {
      const value = await fn();
      return { value, attempts, ms: Date.now() - t0, lastError };
    } catch (e) {
      attempts++;
      lastError = errInfo(e);
      if (Date.now() - t0 > limitMs) throw e;
      await sleep(250);
    }
  }
}

const app = new PrismaClient({ datasources: { db: { url: APP_URL } } });
const admin = new PrismaClient({ datasources: { db: { url: ADMIN_URL } } });
const run = randomUUID().slice(0, 8);
let tenantId = '';

const newBranch = (code: string) => ({ tenantId, code, nameEn: 'f', timezone: 'Africa/Cairo', functionalCurrency: 'EGP' });
const tenantSetting = () =>
  app.$transaction((tx) => tx.$queryRaw<{ t: string | null }[]>`SELECT current_setting('app.tenant_id', true) AS t`).then((r) => r[0].t);

test(`[${MODE}] setup`, async () => {
  const t = await admin.tenant.create({ data: { slug: `ft-${run}`, legalName: 'fault', nameEn: 'fault', reportingCurrency: 'EGP' } });
  tenantId = t.id;
  await withTenant(app, tenantId, (tx) => tx.branch.create({ data: newBranch('F0') }));
});

test(`[${MODE}] PgBouncer PAUSE: an open transaction finishes, new work waits, RESUME releases it`, async (t) => {
  if (!POOLED) return t.skip('no pooler in the direct run');
  let pause: Promise<string> = Promise.resolve('');
  try {
    const inside = await withTenant(app, tenantId, async (tx) => {
      await tx.branch.count();
      pause = fault('pgb-pause'); // blocks until every server connection has been released
      await sleep(600);
      return tx.branch.count(); // the open transaction must still work
    }, LONG);
    assert.ok(inside >= 1);
    await pause; // returns only after the transaction committed and released its server connection
    const t0 = Date.now();
    const waiting = withTenant(app, tenantId, (tx) => tx.branch.count(), LONG);
    await sleep(1500);
    await fault('pgb-resume');
    const n = await waiting;
    const waited = Date.now() - t0;
    t.diagnostic(`pause/resume: open transaction completed; request issued while paused waited ${waited} ms and returned ${n}`);
    assert.ok(waited >= 1400, `request issued during PAUSE should wait for RESUME (waited ${waited} ms)`);
    assert.ok(n >= 1);
  } finally {
    await fault('pgb-resume').catch(() => undefined);
  }
});

async function faultInTransaction(t: { diagnostic: (m: string) => void }, label: string, action: string, codeBase: string) {
  const code = codeBase + run.slice(0, 4).toUpperCase();
  let err = '';
  await assert.rejects(
    withTenant(app, tenantId, async (tx) => {
      await tx.branch.create({ data: newBranch(code) });
      await fault(action);
      await tx.$queryRaw`SELECT 1`; // the connection is gone: this must throw
    }, LONG),
    (e: unknown) => {
      err = errInfo(e);
      return true;
    },
  );
  const rec = await recover(() => tenantSetting());
  const adminRec = await recover(() => admin.branch.count({ where: { tenantId, code } }));
  const afterOk = await recover(() => withTenant(app, tenantId, (tx) => tx.branch.count()));
  t.diagnostic(`${label}: in-flight error: ${err}; app recovered after ${rec.attempts} failed attempts / ${rec.ms} ms (last error: ${rec.lastError || 'none'}); admin client recovered after ${adminRec.attempts} failed attempts / ${adminRec.ms} ms (last error: ${adminRec.lastError || 'none'}); tenant setting on the new connection: ${JSON.stringify(rec.value)}; rows from the interrupted transaction: ${adminRec.value}`);
  assert.equal(adminRec.value, 0, 'the interrupted transaction committed nothing');
  assert.ok(emptyish(rec.value), 'a new connection starts with no tenant context');
  assert.ok(afterOk.value >= 1, 'the same PrismaClient works again without restarting the app');
}

test(`[${MODE}] PgBouncer killed (kill -9) and restarted mid-transaction`, async (t) => {
  if (!POOLED) return t.skip('no pooler in the direct run');
  await faultInTransaction(t, 'pgbouncer kill -9 + restart', 'pgbouncer-restart', 'PB');
});

test(`[${MODE}] PostgreSQL restarted mid-transaction`, async (t) => {
  await faultInTransaction(t, 'postgres container restart', 'postgres-restart', 'PG');
});

test(`[${MODE}] after the faults the data is intact and numbering continues without a gap`, async () => {
  const series = 'ft.after.' + run;
  const next = () =>
    withTenant(app, tenantId, async (tx) => (await tx.$queryRaw<{ v: bigint }[]>`SELECT core.next_sequence(${series}) AS v`)[0].v);
  assert.equal((await recover(next)).value, 1n);
  assert.equal((await recover(next)).value, 2n);
});

after(async () => {
  await app.$disconnect();
  await admin.$disconnect();
});
