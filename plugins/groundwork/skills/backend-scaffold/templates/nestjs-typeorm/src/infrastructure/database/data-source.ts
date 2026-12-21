import { fileURLToPath } from 'node:url';
import { DataSource, type DataSourceOptions } from 'typeorm';

const here = (path: string): string => fileURLToPath(new URL(path, import.meta.url));

/** Connection options for the service's own PostgreSQL database. */
export function dataSourceOptions(url: string): DataSourceOptions {
  return {
    type: 'postgres',
    url,
    entities: [`${here('./entities/')}*.entity.js`],
    migrations: [`${here('./migrations/')}*.js`],
    connectTimeoutMS: 5000,
  };
}

/** For the TypeORM CLI: `npm run build && npm run migration:run`. */
export default new DataSource(dataSourceOptions(process.env.DATABASE_URL ?? ''));
