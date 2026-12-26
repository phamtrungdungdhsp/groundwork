import { Global, Logger, Module, type OnApplicationShutdown } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { DataSource } from 'typeorm';
import type { AppConfig } from '../../common/config/configuration.js';
import { dataSourceOptions } from './data-source.js';

const logger = new Logger('Database');
const message = (error: unknown): string => (error instanceof Error ? error.message : String(error));

/**
 * The service's own database, available everywhere: inject `DataSource`, or a repository once you
 * add one under repositories/ (register it in `providers` and `exports` here).
 */
@Global()
@Module({
  providers: [
    {
      provide: DataSource,
      inject: [ConfigService],
      useFactory: async (config: ConfigService<AppConfig, true>): Promise<DataSource> => {
        const dataSource = new DataSource(dataSourceOptions(config.get('DATABASE_URL', { infer: true })));
        if (config.get('RUN_MIGRATIONS', { infer: true })) {
          try {
            await dataSource.initialize();
            await dataSource.runMigrations();
          } catch (error) {
            throw new Error(`database migration failed: ${message(error)}`, { cause: error });
          }
          logger.log('database migrations applied');
        } else {
          dataSource.initialize().catch((error: unknown) => logger.error(`database connection failed: ${message(error)}`));
        }
        return dataSource;
      },
    },
  ],
  exports: [DataSource],
})
export class DatabaseModule implements OnApplicationShutdown {
  constructor(private readonly dataSource: DataSource) {}

  async onApplicationShutdown(): Promise<void> {
    if (this.dataSource.isInitialized) await this.dataSource.destroy();
  }
}
