import { Inject, Injectable } from '@nestjs/common';
import { DB } from '../db/db.module';
import type { Db } from '../db/db';
import { userSleep } from '../db/schema/userSleep';
import { and, eq, gte, lte, desc, count, notInArray } from 'drizzle-orm';
import type { SyncSleepDto } from './sleep.schema';
import {
  formatDateInTimeZone,
  profileTimeZone,
} from '../common/time/user-date';

@Injectable()
export class SleepService {
  constructor(@Inject(DB) private readonly db: Db) {}

  async sync(userId: string, dto: SyncSleepDto) {
    // Календарный день сна считаем по таймзоне профиля в БД — это источник
    // истины. Ночь относится к дню пробуждения, поэтому используем endDate.
    const timeZone = await profileTimeZone(userId, this.db);
    let synced = 0;
    await this.db.transaction(async (tx) => {
      for (const n of dto.nights) {
        const values = {
          userId,
          startDate: new Date(n.startDate),
          endDate: new Date(n.endDate),
          localDate: formatDateInTimeZone(new Date(n.endDate), timeZone),
          timeInBedSeconds:
            n.timeInBedSeconds != null ? String(n.timeInBedSeconds) : null,
          asleepSeconds:
            n.asleepSeconds != null ? String(n.asleepSeconds) : null,
          awakeSeconds: n.awakeSeconds != null ? String(n.awakeSeconds) : null,
          coreSeconds: n.coreSeconds != null ? String(n.coreSeconds) : null,
          deepSeconds: n.deepSeconds != null ? String(n.deepSeconds) : null,
          remSeconds: n.remSeconds != null ? String(n.remSeconds) : null,
          unspecifiedSeconds:
            n.unspecifiedSeconds != null ? String(n.unspecifiedSeconds) : null,
          awakenings: n.awakenings ?? null,
          onsetLatencySeconds:
            n.onsetLatencySeconds != null
              ? String(n.onsetLatencySeconds)
              : null,
          efficiency: n.efficiency != null ? String(n.efficiency) : null,
          segmentCount: n.segmentCount ?? null,
          heartRateAvg: n.heartRateAvg != null ? String(n.heartRateAvg) : null,
        };
        await tx
          .insert(userSleep)
          .values(values)
          .onConflictDoUpdate({
            target: [userSleep.userId, userSleep.startDate],
            set: {
              endDate: new Date(n.endDate),
              localDate: formatDateInTimeZone(new Date(n.endDate), timeZone),
              timeInBedSeconds:
                n.timeInBedSeconds != null ? String(n.timeInBedSeconds) : null,
              asleepSeconds:
                n.asleepSeconds != null ? String(n.asleepSeconds) : null,
              awakeSeconds:
                n.awakeSeconds != null ? String(n.awakeSeconds) : null,
              coreSeconds: n.coreSeconds != null ? String(n.coreSeconds) : null,
              deepSeconds: n.deepSeconds != null ? String(n.deepSeconds) : null,
              remSeconds: n.remSeconds != null ? String(n.remSeconds) : null,
              unspecifiedSeconds:
                n.unspecifiedSeconds != null
                  ? String(n.unspecifiedSeconds)
                  : null,
              awakenings: n.awakenings ?? null,
              onsetLatencySeconds:
                n.onsetLatencySeconds != null
                  ? String(n.onsetLatencySeconds)
                  : null,
              efficiency: n.efficiency != null ? String(n.efficiency) : null,
              segmentCount: n.segmentCount ?? null,
              heartRateAvg:
                n.heartRateAvg != null ? String(n.heartRateAvg) : null,
            },
          });
        synced += 1;
      }
    });
    return { synced };
  }

  async deleteMissing(
    userId: string,
    startDate: string,
    endDate: string,
    keptStartDates: string[],
  ) {
    const windowStart = new Date(startDate);
    const windowEnd = new Date(endDate);
    const kept = keptStartDates.map((d) => new Date(d));
    const res = await this.db
      .delete(userSleep)
      .where(
        and(
          eq(userSleep.userId, userId),
          gte(userSleep.startDate, windowStart),
          lte(userSleep.startDate, windowEnd),
          kept.length > 0 ? notInArray(userSleep.startDate, kept) : undefined,
        ),
      )
      .returning({ id: userSleep.id });
    return { deleted: res.length };
  }

  async getHistory(
    userId: string,
    from?: string,
    to?: string,
    limit = 200,
    offset = 0,
  ) {
    const conds = [eq(userSleep.userId, userId)];
    if (from) {
      conds.push(gte(userSleep.localDate, from));
    }
    if (to) {
      conds.push(lte(userSleep.localDate, to));
    }

    const where = and(...conds);
    const [rows, countRows] = await Promise.all([
      this.db
        .select()
        .from(userSleep)
        .where(where)
        .orderBy(desc(userSleep.startDate))
        .limit(limit)
        .offset(offset),
      this.db.select({ count: count() }).from(userSleep).where(where),
    ]);
    const total = countRows[0]?.count ?? 0;

    return {
      total,
      nights: rows.map((r) => ({
        startDate: r.startDate.toISOString(),
        endDate: r.endDate.toISOString(),
        localDate: r.localDate,
        timeInBedSeconds:
          r.timeInBedSeconds != null ? Number(r.timeInBedSeconds) : null,
        asleepSeconds: r.asleepSeconds != null ? Number(r.asleepSeconds) : null,
        awakeSeconds: r.awakeSeconds != null ? Number(r.awakeSeconds) : null,
        coreSeconds: r.coreSeconds != null ? Number(r.coreSeconds) : null,
        deepSeconds: r.deepSeconds != null ? Number(r.deepSeconds) : null,
        remSeconds: r.remSeconds != null ? Number(r.remSeconds) : null,
        unspecifiedSeconds:
          r.unspecifiedSeconds != null ? Number(r.unspecifiedSeconds) : null,
        awakenings: r.awakenings,
        onsetLatencySeconds:
          r.onsetLatencySeconds != null ? Number(r.onsetLatencySeconds) : null,
        efficiency: r.efficiency != null ? Number(r.efficiency) : null,
        segmentCount: r.segmentCount,
        heartRateAvg: r.heartRateAvg != null ? Number(r.heartRateAvg) : null,
      })),
    };
  }
}
