/**
 * Error classification and retry policy for tenant transactions (gate items PG-06, PG-07; risk R-05).
 *
 * POLICY (proposed, owner acceptance pending; see docs/phase-1b/ACCEPTANCE-GATE.md):
 *  - CONFLICT  (deadlock 40P01, serialization failure 40001, Prisma P2034): PostgreSQL rolled the whole
 *    transaction back, so running the whole callback again is safe. Retried with bounded backoff.
 *  - UNKNOWN_OUTCOME (P1017 connection closed, P1001/P1002 unreachable, P2028 transaction timeout,
 *    an unclassified error carrying no database code): the commit may or may not have happened.
 *    NOT retried unless the caller says the operation is idempotent (same idempotency key => at most once).
 *  - DUPLICATE (P2002 / 23505), CONSTRAINT (23xxx, P2003, P2004, RLS 42501): a retry cannot succeed; never retried.
 *  - OTHER: never retried.
 *
 * Prisma 6.19.3 reports a deadlock as PrismaClientUnknownRequestError with no `code` (O-1), so the match
 * looks at the SQLSTATE inside the message text as well. That match must be re-tested after every Prisma upgrade.
 */
import type { TenantClient, TenantTx } from './tenant-context.ts';
import { withTenant } from './tenant-context.ts';

export type DbErrorClass = 'CONFLICT' | 'UNKNOWN_OUTCOME' | 'DUPLICATE' | 'CONSTRAINT' | 'OTHER';

const CONFLICT_TEXT = /\b40P01\b|\b40001\b|deadlock detected|could not serialize access/i;
const CONN_CODES = new Set(['P1001', 'P1002', 'P1008', 'P1017', 'P2024', 'P2028']);
const CONSTRAINT_CODES = new Set(['P2003', 'P2004', 'P2011', 'P2012', 'P2014']);

export function classifyDbError(e: unknown): DbErrorClass {
  const x = e as { code?: unknown; message?: unknown; meta?: { code?: unknown }; name?: unknown } | null | undefined;
  if (!x || typeof x !== 'object') return 'OTHER';
  const code = typeof x.code === 'string' ? x.code : undefined;
  const text = `${typeof x.message === 'string' ? x.message : ''} ${typeof x.meta?.code === 'string' ? x.meta.code : ''}`;
  if (code === 'P2034' || CONFLICT_TEXT.test(text)) return 'CONFLICT';
  if (code === 'P2002' || /\b23505\b/.test(text)) return 'DUPLICATE';
  if ((code && CONSTRAINT_CODES.has(code)) || /\b23(503|502|514|001)\b|\b42501\b|row-level security/i.test(text)) return 'CONSTRAINT';
  if (code && CONN_CODES.has(code)) return 'UNKNOWN_OUTCOME';
  if (!code && /Server has closed the connection|Connection (reset|refused|terminated)|Can't reach database server/i.test(text)) return 'UNKNOWN_OUTCOME';
  return 'OTHER';
}

export interface RetryOptions {
  /** Total attempts including the first. Default 4. */
  attempts?: number;
  /** Base delay in ms; the delay doubles each retry with full jitter. Default 20. */
  baseDelayMs?: number;
  /** Caller asserts the callback is safe to repeat even if a previous attempt may have committed (idempotency key). */
  idempotent?: boolean;
  /** Called before each retry, for logging and tests. */
  onRetry?: (info: { attempt: number; cls: DbErrorClass; error: unknown }) => void;
  tx?: { maxWait?: number; timeout?: number };
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export async function withTenantRetry<Tx extends TenantTx, T>(
  client: TenantClient<Tx>,
  tenantId: string,
  fn: (tx: Tx) => Promise<T>,
  opts: RetryOptions = {},
): Promise<T> {
  const attempts = Math.max(1, opts.attempts ?? 4);
  const base = opts.baseDelayMs ?? 20;
  for (let attempt = 1; ; attempt++) {
    try {
      return await withTenant(client, tenantId, fn, opts.tx);
    } catch (e) {
      const cls = classifyDbError(e);
      const retryable = cls === 'CONFLICT' || (cls === 'UNKNOWN_OUTCOME' && opts.idempotent === true);
      if (!retryable || attempt >= attempts) throw e;
      opts.onRetry?.({ attempt, cls, error: e });
      await sleep(Math.random() * base * 2 ** (attempt - 1));
    }
  }
}
