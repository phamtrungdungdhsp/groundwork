import assert from 'node:assert/strict';
import { test } from 'node:test';
import { validateEnv } from './env.validation.js';

test('defaults apply when only the database is set', () => {
  assert.deepEqual(validateEnv({ DATABASE_URL: 'postgres://x' }), {
    DATABASE_URL: 'postgres://x',
    PORT: 3000,
    RUN_MIGRATIONS: true,
  });
});

test('DATABASE_URL is required', () => {
  assert.throws(() => validateEnv({}), /DATABASE_URL is required/);
});

test('RUN_MIGRATIONS can be turned off and rejects other values', () => {
  assert.equal(validateEnv({ DATABASE_URL: 'postgres://x', RUN_MIGRATIONS: 'false' }).RUN_MIGRATIONS, false);
  assert.throws(() => validateEnv({ DATABASE_URL: 'postgres://x', RUN_MIGRATIONS: 'maybe' }), /RUN_MIGRATIONS is invalid/);
});
