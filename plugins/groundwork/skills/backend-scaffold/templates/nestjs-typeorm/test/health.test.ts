import 'reflect-metadata';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { NestFactory } from '@nestjs/core';

test('GET /health answers ok without a database', async () => {
  // ConfigModule reads the environment when app.module is first imported, so set it before.
  process.env.DATABASE_URL = 'postgres://nobody@127.0.0.1:1/none';
  process.env.RUN_MIGRATIONS = 'false';
  const { AppModule } = await import('../src/app.module.js');
  const { configureHttpApp } = await import('../src/infrastructure/http/http-app.js');

  const app = await NestFactory.create(AppModule, { logger: ['error'], abortOnError: false });
  configureHttpApp(app);
  await app.listen(0, '127.0.0.1');
  try {
    const response = await fetch(`${await app.getUrl()}/health`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { status: 'ok' });
  } finally {
    await app.close();
  }
});
