-- Deployment script (not a migration). Provisions or rotates the actor-assertion verification key (follow-up F-5, migration 0017).
-- The secret is NEVER in git and NEVER on a command line: it is read from the environment of the operator's shell.
--   export ACTOR_ASSERTION_KEY_HEX=$(openssl rand -hex 32)     # >= 32 bytes; keep the same value for the issuer service (its own secret store)
--   psql -v kid=k2026-12 -f db/ops/actor_assertion_keys.sql    # run as a role that may SET ROLE app_migrator
-- Rotation: run again with a new kid and a new secret (both keys verify while the issuer switches), then retire the old one:
--   psql -v kid=k2026-12 -v retire=k2026-06 -f db/ops/actor_assertion_keys.sql
-- A RETIRED key verifies nothing, including assertions that have not yet expired (their life is 300 seconds at most).
-- The script prints the kid and a short fingerprint (sha256 of the secret, first 8 hex digits) so two operators can confirm they hold the
-- same secret without ever displaying it. It does not print the secret.
\set ON_ERROR_STOP on
\if :{?kid} \else \echo 'usage: ACTOR_ASSERTION_KEY_HEX=<64+ hex digits> psql -v kid=<key id> [-v retire=<old key id>] -f actor_assertion_keys.sql' \quit \endif
\set secret_hex `printenv ACTOR_ASSERTION_KEY_HEX`
SELECT (length(:'secret_hex') >= 64 AND :'secret_hex' ~ '^[0-9a-fA-F]+$' AND length(:'secret_hex') % 2 = 0) AS secret_ok \gset
\if :secret_ok \else \echo 'ACTOR_ASSERTION_KEY_HEX must be set to at least 64 hex digits (32 bytes), an even count'  \quit \endif

BEGIN;
SET LOCAL ROLE app_migrator;
INSERT INTO core.actor_assertion_keys (kid, secret) VALUES (:'kid', decode(:'secret_hex', 'hex'));
\if :{?retire}
UPDATE core.actor_assertion_keys SET status = 'RETIRED', retired_at = now() WHERE kid = :'retire' AND status = 'ACTIVE';
\endif
SELECT kid, status, left(encode(sha256(secret), 'hex'), 8) AS fingerprint FROM core.actor_assertion_keys ORDER BY created_at;
COMMIT;
