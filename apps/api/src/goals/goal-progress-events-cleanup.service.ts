import { Inject, Injectable } from '@nestjs/common';
import type { OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { sql } from 'drizzle-orm';
import type { Db } from '../db/db';
import { DB } from '../db/db.module';

const CLEANUP_INTERVAL_MS = 6 * 60 * 60 * 1_000; // 6 hours
const RETENTION_DAYS = 90;

@Injectable()
export class GoalProgressEventsCleanupService
  implements OnModuleInit, OnModuleDestroy
{
  private interval?: ReturnType<typeof setInterval>;

  constructor(@Inject(DB) private readonly db: Db) {}

  onModuleInit() {
    this.interval = setInterval(() => void this.cleanup(), CLEANUP_INTERVAL_MS);
    this.interval.unref();
  }

  onModuleDestroy() {
    if (this.interval) clearInterval(this.interval);
  }

  private async cleanup() {
    try {
      await this.db.execute(sql`
        DELETE FROM app.goal_progress_events
        WHERE created_at < now() - (${RETENTION_DAYS} * interval '1 day')
      `);
    } catch {
      // Cleanup is best-effort and must not affect user requests.
    }
  }
}
