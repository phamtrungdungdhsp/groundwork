import { Controller, Get } from '@nestjs/common';
import type { HealthResponse } from '../../dto/health.dto.js';

@Controller('health')
export class HealthController {
  /** Liveness: answers as soon as the process serves HTTP. It does not touch the database. */
  @Get()
  health(): HealthResponse {
    return { status: 'ok' };
  }
}
