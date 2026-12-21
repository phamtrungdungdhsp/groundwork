/** Settings read once at start, validated by env.validation.ts. */
export interface AppConfig {
  DATABASE_URL: string;
  PORT: number;
  /** Connect and apply migrations at start. Off, the service starts without waiting for the database. */
  RUN_MIGRATIONS: boolean;
}

export const DEFAULT_PORT = 3000;
