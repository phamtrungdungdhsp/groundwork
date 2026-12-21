import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { validateEnv } from './common/config/env.validation.js';
import { HealthModule } from './controllers/routes/health/health.module.js';
import { DatabaseModule } from './infrastructure/database/database.module.js';

/**
 * Root wiring. Infrastructure modules (database, one per port) are global and imported here once;
 * route modules (one per domain, in controllers/routes/) are added below.
 */
@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true, ignoreEnvFile: true, validate: validateEnv }),
    DatabaseModule,
    HealthModule,
  ],
})
export class AppModule {}
