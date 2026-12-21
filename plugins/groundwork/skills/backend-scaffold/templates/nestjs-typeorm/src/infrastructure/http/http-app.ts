import { type INestApplication, ValidationPipe } from '@nestjs/common';
import { AllExceptionsFilter } from './middleware/all-exceptions.filter.js';

/** HTTP setup shared by main.ts and the tests: request validation and the error envelope. An HTTP tool, not business logic. */
export function configureHttpApp(app: INestApplication): void {
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }));
  app.useGlobalFilters(new AllExceptionsFilter());
}
