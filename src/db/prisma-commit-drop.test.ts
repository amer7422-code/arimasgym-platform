/**
 * PG-07 remaining cases, on a real database (direct, then through PgBouncer pool 1 and 2):
 *  1. The network drops exactly at COMMIT. A small TCP proxy sits between Prisma and the database (or the pooler) and,
 *     when it sees the COMMIT message, either
 *       - "ack-lost":  forwards COMMIT, lets the server answer, and cuts the client connection WITHOUT passing the answer on
 *                      (the commit happened, the client does not know);
 *       - "pre-commit": cuts both connections WITHOUT forwarding COMMIT (the commit did not happen, the client does not know).
 *     This makes the unknown-outcome case deterministic. It models a lost connection at the TCP level; it is not a real
 *     network partition, and the proxy recognises COMMIT by its text in the client's bytes.
 *  2. idle_in_transaction_session_timeout: the server ends a session that sits idle inside a transaction.
 *     The value is applied with SET LOCAL inside the transaction (a role-level ALTER ROLE would not reach pooled server
 *     connections that are already open, so the role-level setting is NOT tested here).
 * Not covered: TCP keepalive (its effect needs a silent network partition), real packet loss, latency.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';
import { randomUUID } from 'node:crypto';
import { PrismaClient } from '@prisma/client';
import { withTenant } from './tenant-context.ts';
import { withTenantRetry, classifyDbError } from './retry.ts';

function need(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is required`);
  return v;
}
const APP_URL = need('APP_URL');
const ADMIN_URL = need('ADMIN_URL');
const MODE = process.env.MODE ?? 'unspecified';
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const errInfo = (e: unknown) => {
  const x = e as { constructor?: { name?: string }; code?: string; message?: string };
  const last = String(x?.message ?? '').trim().split('\n').pop()?.slice(0, 160);
  return `${x?.constructor?.name} code=${x?.code} class=${classifyDbError(e)} msg="${last}"`;
};
const LONG = { maxWait: 30_000, timeout: 60_000 };

type Armed = 'ack-lost' | 'pre-commit' | null;

/** One-shot fault proxy. Unarmed it is a transparent TCP relay. */
function startProxy(targetHost: string, targetPort: number) {
  let armed: Armed = null;
  let fired = 0;
  const server = net.createServer((client) => {
    const upstream = net.connect(targetPort, targetHost);
    let swallowServerReply = false;
    const kill = () => { client.destroy(); upstream.destroy(); };
    client.on('error', () => kill());
    upstream.on('error', () => kill());
    client.on('close', () => upstream.destroy());
    upstream.on('close', () => client.destroy());
    client.on('data', (raw: Buffer | string) => {
      const chunk = Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
      if (armed && chunk.indexOf('COMMIT\0') !== -1) {
        const mode = armed;
        armed = null;
        fired++;
        if (mode === 'pre-commit') return kill();
        swallowServerReply = true;
      }
      upstream.write(chunk);
    });
    upstream.on('data', (raw: Buffer | string) => {
      if (swallowServerReply) return kill(); // the server has answered COMMIT: drop that answer and the connection
      client.write(raw);
    });
  });
  return new Promise<{ port: number; arm: (m: Exclude<Armed, null>) => void; fired: () => number; close: () => Promise<void> }>((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      resolve({
        port: (server.address() as net.AddressInfo).port,
        arm: (m) => { armed = m; },
        fired: () => fired,
        close: () => new Promise<void>((r) => server.close(() => r())),
      });
    });
  });
}

const target = new URL(APP_URL);
const admin = new PrismaClient({ datasources: { db: { url: ADMIN_URL } } });
const direct = new PrismaClient({ datasources: { db: { url: APP_URL } } });
const run = randomUUID().slice(0, 8);
let tenantId = '';
let proxy: Awaited<ReturnType<typeof startProxy>>;
let viaProxy: PrismaClient;

const newBranch = (code: string) => ({ tenantId, code, nameEn: 'cd', timezone: 'Africa/Cairo', functionalCurrency: 'EGP' });
const count = (code: string) => admin.branch.count({ where: { tenantId, code } });

before(async () => {
  const t = await admin.tenant.create({ data: { slug: `cd-${run}`, legalName: 'commit-drop', nameEn: 'commit-drop', reportingCurrency: 'EGP' } });
  tenantId = t.id;
  proxy = await startProxy(target.hostname, Number(target.port || 5432));
  const u = new URL(APP_URL);
  u.hostname = '127.0.0.1';
  u.port = String(proxy.port);
  viaProxy = new PrismaClient({ datasources: { db: { url: u.toString() } } });
  await withTenant(viaProxy, tenantId, (tx) => tx.branch.count()); // warm the connection before arming
});

after(async () => {
  await viaProxy.$disconnect();
  await direct.$disconnect();
  await admin.$disconnect();
  await proxy.close();
});

test(`[${MODE}] COMMIT sent, answer lost: the caller gets an error although the commit HAPPENED`, async (t) => {
  const code = 'AL' + run.slice(0, 5).toUpperCase();
  proxy.arm('ack-lost');
  let err: unknown;
  await withTenant(viaProxy, tenantId, (tx) => tx.branch.create({ data: newBranch(code) }), LONG).catch((e) => { err = e; });
  t.diagnostic(`ack-lost: caller error: ${err ? errInfo(err) : 'none'}; fired=${proxy.fired()}; rows committed=${await count(code)}`);
  assert.ok(err, 'the caller must see an error, never a silent success');
  assert.equal(classifyDbError(err), 'UNKNOWN_OUTCOME', 'classified as unknown outcome (commit may have happened)');
  assert.equal(await count(code), 1, 'the commit did happen although the caller got an error: an error here does not mean rollback');
  const after = await withTenant(viaProxy, tenantId, (tx) => tx.branch.count());
  assert.ok(after >= 1, 'the same client works again on a new connection');
});

test(`[${MODE}] connection cut BEFORE COMMIT reaches the server: error, nothing committed`, async (t) => {
  const code = 'PC' + run.slice(0, 5).toUpperCase();
  proxy.arm('pre-commit');
  let err: unknown;
  await withTenant(viaProxy, tenantId, (tx) => tx.branch.create({ data: newBranch(code) }), LONG).catch((e) => { err = e; });
  t.diagnostic(`pre-commit: caller error: ${err ? errInfo(err) : 'none'}; fired=${proxy.fired()}; rows committed=${await count(code)}`);
  assert.ok(err, 'the caller must see an error');
  assert.equal(classifyDbError(err), 'UNKNOWN_OUTCOME');
  assert.equal(await count(code), 0, 'nothing was committed');
});

test(`[${MODE}] an idempotent operation retried after a lost COMMIT answer ends up applied exactly once`, async (t) => {
  const code = 'RA' + run.slice(0, 5).toUpperCase();
  const retries: string[] = [];
  proxy.arm('ack-lost');
  await withTenantRetry(viaProxy, tenantId, (tx) => tx.branch.createMany({ data: [newBranch(code)], skipDuplicates: true }), {
    idempotent: true, baseDelayMs: 5, tx: LONG, onRetry: (i) => retries.push(`${i.cls}@${i.attempt}`),
  });
  t.diagnostic(`retry after ack-lost: retries=[${retries.join(',')}] rows=${await count(code)}`);
  assert.deepEqual(retries.length, 1, 'one retry');
  assert.equal(await count(code), 1, 'applied exactly once (the retry found the row already there)');
});

test(`[${MODE}] an idempotent operation retried after a cut BEFORE COMMIT ends up applied exactly once`, async (t) => {
  const code = 'RP' + run.slice(0, 5).toUpperCase();
  const retries: string[] = [];
  proxy.arm('pre-commit');
  await withTenantRetry(viaProxy, tenantId, (tx) => tx.branch.createMany({ data: [newBranch(code)], skipDuplicates: true }), {
    idempotent: true, baseDelayMs: 5, tx: LONG, onRetry: (i) => retries.push(`${i.cls}@${i.attempt}`),
  });
  t.diagnostic(`retry after pre-commit: retries=[${retries.join(',')}] rows=${await count(code)}`);
  assert.deepEqual(retries.length, 1, 'one retry');
  assert.equal(await count(code), 1, 'applied exactly once');
});

test(`[${MODE}] a NON-idempotent caller is not retried after an unknown outcome`, async () => {
  const code = 'NI' + run.slice(0, 5).toUpperCase();
  let calls = 0;
  proxy.arm('ack-lost');
  await assert.rejects(() =>
    withTenantRetry(viaProxy, tenantId, async (tx) => { calls++; await tx.branch.create({ data: newBranch(code) }); }, { baseDelayMs: 5, tx: LONG }),
  );
  assert.equal(calls, 1, 'the callback ran once; no automatic retry');
  assert.equal(await count(code), 1, 'and the row is there (it was committed): a blind retry would have hit the unique key');
});

test(`[${MODE}] idle_in_transaction_session_timeout ends a transaction left idle; nothing is committed; the client recovers`, async (t) => {
  const code = 'ID' + run.slice(0, 5).toUpperCase();
  let err: unknown;
  await withTenant(direct, tenantId, async (tx) => {
    await tx.$executeRaw`SET LOCAL idle_in_transaction_session_timeout = '1500ms'`;
    await tx.branch.create({ data: newBranch(code) });
    await sleep(3500); // idle inside the transaction, longer than the timeout
    await tx.$queryRaw`SELECT 1`;
  }, LONG).catch((e) => { err = e; });
  t.diagnostic(`idle-in-transaction: caller error: ${err ? errInfo(err) : 'none'}; rows committed=${await count(code)}`);
  assert.ok(err, 'the server must have ended the idle transaction and the caller must see an error');
  assert.equal(await count(code), 0, 'nothing committed');
  let ok = false;
  for (let i = 0; i < 20 && !ok; i++) {
    ok = await withTenant(direct, tenantId, (tx) => tx.branch.count()).then(() => true, () => false);
    if (!ok) await sleep(250);
  }
  assert.ok(ok, 'the same client works again');
});

// ---- Role-level settings (db/ops/app_role_settings.sql, applied by db/ci/prepare_prisma_db.sh with idle_tx=8s) ----
const ROLE_IDLE_MS = Number(process.env.ROLE_IDLE_MS ?? 8000);

test(`[${MODE}] the app role carries the role-level connection settings on a fresh session`, async (t) => {
  const rows = await withTenant(direct, tenantId, (tx) => tx.$queryRaw<{ name: string; setting: string; source: string }[]>`
    SELECT name, setting, source FROM pg_settings
     WHERE name IN ('idle_in_transaction_session_timeout','tcp_keepalives_idle','tcp_keepalives_interval','tcp_keepalives_count')
     ORDER BY name`);
  t.diagnostic(`role settings seen by ${MODE}: ${rows.map((r) => `${r.name}=${r.setting}(${r.source})`).join(' ')}`);
  const by = Object.fromEntries(rows.map((r) => [r.name, r]));
  assert.equal(by.idle_in_transaction_session_timeout?.setting, String(ROLE_IDLE_MS));
  assert.equal(by.idle_in_transaction_session_timeout?.source, 'user', 'it comes from the role, not from the session or a SET LOCAL');
  assert.equal(by.tcp_keepalives_idle?.setting, '60');
  assert.equal(by.tcp_keepalives_interval?.setting, '10');
  assert.equal(by.tcp_keepalives_count?.setting, '6');
});

test(`[${MODE}] role-level idle_in_transaction_session_timeout ends an idle transaction with NO per-transaction SET`, async (t) => {
  const code = 'RI' + run.slice(0, 5).toUpperCase();
  let err: unknown;
  await withTenant(direct, tenantId, async (tx) => {
    await tx.branch.create({ data: newBranch(code) });
    await sleep(ROLE_IDLE_MS + 2000);
    await tx.$queryRaw`SELECT 1`;
  }, { maxWait: 30_000, timeout: 60_000 }).catch((e) => { err = e; });
  t.diagnostic(`role-level idle: caller error: ${err ? errInfo(err) : 'none'}; rows committed=${await count(code)}`);
  assert.ok(err, 'the server must end the idle transaction by the role-level setting alone');
  assert.equal(await count(code), 0, 'nothing committed');
});
