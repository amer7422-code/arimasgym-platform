// CI helper for db/ci/actor_assertion_interop.sh: mints one assertion with the REAL issuer code and prints it.
// Inputs come from the environment so no secret is on a command line: KID, SECRET_HEX, TENANT, ACTOR, [TTL], [JTI], [NOW_EPOCH].
import { mintActorAssertion } from '../../src/security/actor-assertion.ts';

const need = (name: string): string => {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is required`);
  return v;
};

const token = mintActorAssertion(
  { kid: need('KID'), secret: Buffer.from(need('SECRET_HEX'), 'hex') },
  {
    tenantId: need('TENANT'),
    actorId: need('ACTOR'),
    ttlSeconds: process.env.TTL ? Number(process.env.TTL) : undefined,
    jti: process.env.JTI || undefined,
    now: process.env.NOW_EPOCH ? new Date(Number(process.env.NOW_EPOCH) * 1000) : undefined,
  },
);
process.stdout.write(token);
