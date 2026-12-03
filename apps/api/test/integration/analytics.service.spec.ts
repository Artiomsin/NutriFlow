import { afterAll, beforeAll, describe, expect, it } from 'bun:test';
import { ConfigModule } from '@nestjs/config';

import { AnalyticsService } from '../../src/analytics/analytics.service';
import { AnalyticsModule } from '../../src/analytics/analytics.module';
import { DbModule } from '../../src/db/db.module';
import { userGoals } from '../../src/db/schema/userGoals';
import { createTestModule } from '../utils/app';
import { createTestDb } from '../utils/db';
import type { TestDb, TestTx } from '../utils/db';
import { createDailySummary, createProfile, createUser } from '../utils/seed';

let db: TestDb;
let tx: TestTx;
let rollback: () => Promise<void>;
let service: AnalyticsService;

beforeAll(async () => {
  db = createTestDb();
  const opened = await db.openTx();
  tx = opened.tx;
  rollback = opened.rollback;

  const moduleRef = await createTestModule(
    {
      imports: [
        ConfigModule.forRoot({ isGlobal: true }),
        DbModule,
        AnalyticsModule,
      ],
    },
    tx,
  );
  service = moduleRef.get(AnalyticsService);
});

afterAll(async () => {
  await rollback();
  await db.close();
});

async function seedVersions(
  userId: string,
  changeAt: Date,
  oldCalories = 2000,
  newCalories = 3000,
) {
  await tx.insert(userGoals).values({
    userId,
    dailyCaloriesGoal: oldCalories,
    source: 'initial',
    startedAt: new Date('2026-01-01T00:00:00.000Z'),
    endedAt: changeAt,
    createdAt: new Date('2026-01-01T00:00:00.000Z'),
    updatedAt: changeAt,
  });

  await tx.insert(userGoals).values({
    userId,
    dailyCaloriesGoal: newCalories,
    source: 'user',
    startedAt: changeAt,
    endedAt: null,
    createdAt: changeAt,
    updatedAt: changeAt,
  });
}

describe('AnalyticsService.getCustomRange', () => {
  it('compares a past range with the goal active at its end', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);
    await seedVersions(user.id, new Date('2026-01-11T00:00:00.000Z'));

    for (let day = 1; day <= 14; day++) {
      await createDailySummary(tx, user.id, {
        date: `2026-01-${String(day).padStart(2, '0')}`,
        totalCalories: 2000,
      });
    }

    const beforeChange = await service.getCustomRange(
      user.id,
      '2026-01-01',
      '2026-01-07',
    );
    expect(beforeChange.goalCalories).toBe(2000);
    expect(beforeChange.goalCaloriesPct).toBe(100);

    const afterChange = await service.getCustomRange(
      user.id,
      '2026-01-08',
      '2026-01-14',
    );
    expect(afterChange.goalCalories).toBe(3000);
    expect(afterChange.goalCaloriesPct).toBe(67);
  });

  it('resolves the range end in the profile time zone', async () => {
    // Goal changed at 01:00 on Jan 12 in Moscow == Jan 11 22:00 UTC.
    const changeAt = new Date('2026-01-11T22:00:00.000Z');

    const utcUser = await createUser(tx);
    await createProfile(tx, utcUser.id, { timeZone: 'UTC' });
    await seedVersions(utcUser.id, changeAt);

    const utc = await service.getCustomRange(
      utcUser.id,
      '2026-01-05',
      '2026-01-11',
    );
    expect(utc.goalCalories).toBe(3000);

    const moscowUser = await createUser(tx);
    await createProfile(tx, moscowUser.id, { timeZone: 'Europe/Moscow' });
    await seedVersions(moscowUser.id, changeAt);

    const moscow = await service.getCustomRange(
      moscowUser.id,
      '2026-01-05',
      '2026-01-11',
    );
    expect(moscow.goalCalories).toBe(2000);
  });

  it('counts missed days as zero (variant A)', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);
    await tx.insert(userGoals).values({
      userId: user.id,
      dailyCaloriesGoal: 2000,
      dailyProteinGoal: 100,
      dailyWaterGoal: 2000,
      source: 'initial',
      startedAt: new Date('2026-02-01T00:00:00.000Z'),
      endedAt: null,
      createdAt: new Date('2026-02-01T00:00:00.000Z'),
      updatedAt: new Date('2026-02-01T00:00:00.000Z'),
    });

    // Only 2 of 7 days tracked, both at 100% of goal.
    await createDailySummary(tx, user.id, {
      date: '2026-02-01',
      totalCalories: 2000,
      totalProtein: 100,
      totalWaterMl: 2000,
    });
    await createDailySummary(tx, user.id, {
      date: '2026-02-02',
      totalCalories: 2000,
      totalProtein: 100,
      totalWaterMl: 2000,
    });

    const result = await service.getCustomRange(
      user.id,
      '2026-02-01',
      '2026-02-07',
    );

    expect(result.totalDays).toBe(7);
    expect(result.daysTracked).toBe(2);
    // 2 perfect days out of 7 => 29%, not 100%.
    expect(result.goalCaloriesPct).toBe(29);
    expect(result.goalProteinPct).toBe(29);
    expect(result.goalWaterPct).toBe(29);
    expect(result.averageCalories).toBe(571.4);
    expect(result.sleepNightsTracked).toBe(0);
  });

  it('does not let water-only days dilute food percentages', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);
    await tx.insert(userGoals).values({
      userId: user.id,
      dailyCaloriesGoal: 2000,
      dailyWaterGoal: 2000,
      source: 'initial',
      startedAt: new Date('2026-03-01T00:00:00.000Z'),
      endedAt: null,
      createdAt: new Date('2026-03-01T00:00:00.000Z'),
      updatedAt: new Date('2026-03-01T00:00:00.000Z'),
    });

    await createDailySummary(tx, user.id, {
      date: '2026-03-01',
      totalCalories: 2000,
      totalWaterMl: 0,
    });
    // Water-only day: should not reduce calorie pct.
    await createDailySummary(tx, user.id, {
      date: '2026-03-02',
      totalCalories: 0,
      totalWaterMl: 2000,
    });

    const result = await service.getCustomRange(
      user.id,
      '2026-03-01',
      '2026-03-02',
    );

    // Variant A over 2 days: 2000/(2000*2)=50%, 2000/(2000*2)=50%.
    expect(result.goalCaloriesPct).toBe(50);
    expect(result.goalWaterPct).toBe(50);
    expect(result.foodDaysTracked).toBe(1);
    expect(result.waterDaysTracked).toBe(1);
  });
});
