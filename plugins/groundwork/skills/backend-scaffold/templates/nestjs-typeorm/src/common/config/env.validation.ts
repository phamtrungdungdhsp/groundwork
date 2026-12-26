import { type AppConfig, DEFAULT_PORT } from './configuration.js';

/** Reads and checks the environment; an invalid value stops the service at start. */
export function validateEnv(env: Record<string, unknown>): AppConfig {
  const text = (key: string): string | undefined => {
    const value = env[key];
    return typeof value === 'string' && value.trim() !== '' ? value.trim() : undefined;
  };

  const databaseUrl = text('DATABASE_URL');
  if (!databaseUrl) throw new Error('DATABASE_URL is required');

  const portText = text('PORT');
  const port = portText === undefined ? DEFAULT_PORT : Number(portText);
  if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error(`PORT is invalid: ${portText}`);

  const migrations = text('RUN_MIGRATIONS');
  let runMigrations: boolean;
  if (migrations === undefined || migrations === 'true' || migrations === '1') runMigrations = true;
  else if (migrations === 'false' || migrations === '0') runMigrations = false;
  else throw new Error(`RUN_MIGRATIONS is invalid: ${migrations}`);

  return { DATABASE_URL: databaseUrl, PORT: port, RUN_MIGRATIONS: runMigrations };
}
