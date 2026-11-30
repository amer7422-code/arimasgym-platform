/**
 * Tenant context wrapper (Phase 1B-5).
 *
 * The ONLY sanctioned way to touch tenant data: open a transaction, call core.set_tenant(...) first
 * (transaction-local, so safe under PgBouncer transaction pooling), then run the caller's work in that
 * same transaction. The tenant id must come from the authenticated principal, never from request input.
 *
 * Written against a minimal structural type so it can be type-checked and unit-tested without Prisma.
 * Compatibility with the real PrismaClient types is NOT yet verified (Prisma is not installed here).
 */

export interface TenantTx {
  $executeRaw(strings: TemplateStringsArray, ...values: unknown[]): Promise<number>;
}

export interface TenantClient<Tx extends TenantTx> {
  $transaction<T>(fn: (tx: Tx) => Promise<T>, options?: { maxWait?: number; timeout?: number }): Promise<T>;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export class TenantContextError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'TenantContextError';
  }
}

export async function withTenant<Tx extends TenantTx, T>(
  client: TenantClient<Tx>,
  tenantId: string,
  fn: (tx: Tx) => Promise<T>,
  options?: { maxWait?: number; timeout?: number },
): Promise<T> {
  if (typeof tenantId !== 'string' || !UUID_RE.test(tenantId)) {
    throw new TenantContextError('tenantId must be a UUID');
  }
  return client.$transaction(async (tx) => {
    await tx.$executeRaw`SELECT core.set_tenant(${tenantId}::uuid)`;
    return fn(tx);
  }, options);
}
