import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { validateEnv } from './common/config/env.validation.js';
import { HealthModule } from './application/health/health.module.js';
import { DatabaseModule } from './infrastructure/database/database.module.js';

/**
 * Root wiring. Infrastructure modules (database, one per port) are global and imported here once;
 * domain modules (application/<domain>/<domain>.module.ts) are added below.
 */
@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true, ignoreEnvFile: true, validate: validateEnv }),
    DatabaseModule,
    HealthModule,
  ],
})
export class AppModule {}
