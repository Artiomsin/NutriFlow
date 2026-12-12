import { afterAll, beforeAll, describe, expect, it } from 'bun:test';
import { randomUUID } from 'node:crypto';
import { ConfigModule } from '@nestjs/config';
import { BadRequestException, NotFoundException } from '@nestjs/common';
import { and, eq } from 'drizzle-orm';

import { createDb } from '../../src/db/db';
import { DbModule } from '../../src/db/db.module';
import { goalHistory } from '../../src/db/schema/goalHistory';
import { userGoals } from '../../src/db/schema/userGoals';
import { userProfiles } from '../../src/db/schema/userProfiles';
import { users } from '../../src/db/schema/users';
import { GoalsModule } from '../../src/goals/goals.module';
import { GoalsService } from '../../src/goals/goals.service';
import { createTestModule } from '../utils/app';
import { createTestDb } from '../utils/db';
import type { TestDb, TestTx } from '../utils/db';
import { createProfile, createUser } from '../utils/seed';

let db: TestDb;
let tx: TestTx;
let rollback: () => Promise<void>;
let service: GoalsService;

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
        GoalsModule,
      ],
    },
    tx,
  );
  service = moduleRef.get(GoalsService);
});

afterAll(async () => {
  await rollback();
  await db.close();
});

async function loadHistory(userId: string, reason: string) {
  return tx
    .select()
    .from(goalHistory)
    .where(and(eq(goalHistory.userId, userId), eq(goalHistory.reason, reason)));
}

describe('GoalsService.findByUserId', () => {
  it('throws when the user has no goals', async () => {
    const user = await createUser(tx);
    expect(service.findByUserId(user.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it('returns the stored goals', async () => {
    const user = await createUser(tx);
    await service.update(user.id, { dailyCaloriesGoal: 2000 });

    const goals = await service.findByUserId(user.id);
    expect(goals.dailyCaloriesGoal).toBe(2000);
  });
});

describe('GoalsService.update', () => {
  it('creates user goals and records history when none exist', async () => {
    const user = await createUser(tx);
    const goals = (await service.update(user.id, {
      dailyCaloriesGoal: 2100,
      dailyStepsGoal: 7000,
    }))!;

    expect(goals.source).toBe('user');
    expect(goals.dailyCaloriesGoal).toBe(2100);

    const history = await loadHistory(user.id, 'user_edit');
    expect(history.length).toBeGreaterThan(0);
    expect(history.every((h) => h.source === 'user')).toBe(true);
  });

  it('coalesces consecutive edits to the same goal into one history entry', async () => {
    const user = await createUser(tx);
    await service.update(user.id, { dailyCaloriesGoal: 2000 });

    const [firstEntry] = await loadHistory(user.id, 'user_edit');
    const sessionStart = new Date(Date.now() - 5 * 60 * 1000);
    await tx
      .update(goalHistory)
      .set({ createdAt: sessionStart, updatedAt: sessionStart })
      .where(eq(goalHistory.id, firstEntry!.id));

    const updated = (await service.update(user.id, {
      dailyCaloriesGoal: 2400,
    }))!;

    expect(updated.dailyCaloriesGoal).toBe(2400);

    const history = await loadHistory(user.id, 'user_edit');
    const calories = history.filter((h) => h.metric === 'dailyCaloriesGoal');
    expect(calories).toHaveLength(1);
    expect(calories[0]?.id).toBe(firstEntry?.id);
    expect(calories[0]?.oldValue).toBeNull();
    expect(calories[0]?.newValue).toBe(2400);
    expect(calories[0]?.createdAt.getTime()).toBe(sessionStart.getTime());
    expect(calories[0]?.updatedAt.getTime()).toBeGreaterThan(
      sessionStart.getTime(),
    );
  });

  it('serializes simultaneous edits so they create one history entry', async () => {
    const concurrentDb = createDb(db.pool);
    const concurrentService = new GoalsService(concurrentDb);
    const [user] = await concurrentDb
      .insert(users)
      .values({ email: `concurrent-goals-${randomUUID()}@test.com` })
      .returning();

    try {
      await Promise.all([
        concurrentService.update(user!.id, { dailyCaloriesGoal: 2100 }),
        concurrentService.update(user!.id, { dailyCaloriesGoal: 2200 }),
      ]);

      const history = await concurrentDb
        .select()
        .from(goalHistory)
        .where(
          and(
            eq(goalHistory.userId, user!.id),
            eq(goalHistory.metric, 'dailyCaloriesGoal'),
            eq(goalHistory.reason, 'user_edit'),
          ),
        );

      expect(history).toHaveLength(1);
      expect(history[0]?.oldValue).toBeNull();
      expect([2100, 2200].includes(history[0]?.newValue ?? -1)).toBe(true);
    } finally {
      await concurrentDb.delete(users).where(eq(users.id, user!.id));
    }
  });
});

describe('GoalsService.calculate', () => {
  it('throws when the profile is missing', async () => {
    const user = await createUser(tx);
    expect(service.calculate(user.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it('throws when the profile is incomplete', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, { activityLevel: null });

    expect(service.calculate(user.id)).rejects.toBeInstanceOf(
      BadRequestException,
    );
  });

  it('creates initial goals from a complete profile', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 180,
      age: 30,
      gender: 'male',
      goal: 'maintain',
      activityLevel: 'medium',
    });

    const goals = (await service.calculate(user.id))!;
    expect(goals.source).toBe('initial');
    expect(goals.dailyCaloriesGoal).toBe(2759);
    expect(goals.dailyProteinGoal).toBe(128);
    expect(goals.dailyWaterGoal).toBe(2800);
    expect(goals.dailyStepsGoal).toBe(8000);
    expect(goals.nightlySleepMinMinutes).toBe(420);

    const history = await loadHistory(user.id, 'initial_calculation');
    expect(history.length).toBeGreaterThan(0);
  });

  it('preserves manually fixed metrics and recalculates the remaining goals', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);

    await service.update(user.id, {
      dailyCaloriesGoal: 3000,
    });

    await tx
      .update(userProfiles)
      .set({ weight: 95, updatedAt: new Date() })
      .where(eq(userProfiles.userId, user.id));

    const goals = (await service.calculate(user.id))!;

    expect(goals.mode).toBe('auto');
    expect(goals.dailyCaloriesGoal).toBe(3000);
    expect(goals.fixedMetrics).toContain('dailyCaloriesGoal');
    expect(goals.manualOverrides?.dailyCaloriesGoal?.value).toBe(3000);
    expect(goals.source).toBe('initial');
  });
});

describe('GoalsService.resetToAutomatic', () => {
  it('overwrites a manual source with freshly calculated goals', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);
    await service.update(user.id, { dailyCaloriesGoal: 3000 });

    const goals = (await service.resetToAutomatic(user.id))!;
    expect(goals.source).toBe('initial');
    expect(goals.dailyCaloriesGoal).toBe(2759);

    const history = await loadHistory(user.id, 'manual_reset_to_automatic');
    expect(history.length).toBeGreaterThan(0);
  });
});

describe('GoalsService personalized recalculation', () => {
  it('recalculates personalized goals from current profile on the next calculation', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id);
    await service.calculate(user.id);

    await tx
      .update(userGoals)
      .set({ source: 'personalized' })
      .where(eq(userGoals.userId, user.id));

    const goals = (await service.calculate(user.id))!;
    expect(goals.source).toBe('personalized');
    expect(goals.dailyCaloriesGoal).toBe(2759);
  });
});

describe('GoalsService.findByUserId by date', () => {
  async function seedVersions(userId: string) {
    const first = await service.update(userId, {
      dailyCaloriesGoal: 2000,
      dailyStepsGoal: 6000,
    });
    const second = await service.update(userId, { dailyCaloriesGoal: 2500 });

    await tx
      .update(userGoals)
      .set({
        startedAt: new Date('2026-01-01T00:00:00.000Z'),
        endedAt: new Date('2026-01-11T00:00:00.000Z'),
      })
      .where(eq(userGoals.id, first!.id));

    await tx
      .update(userGoals)
      .set({ startedAt: new Date('2026-01-11T00:00:00.000Z') })
      .where(eq(userGoals.id, second!.id));

    return { first, second };
  }

  it('returns the version that was active on that day', async () => {
    const user = await createUser(tx);
    await seedVersions(user.id);

    const firstDay = await service.findByUserId(user.id, '2026-01-01');
    expect(firstDay.dailyCaloriesGoal).toBe(2000);

    const beforeChange = await service.findByUserId(user.id, '2026-01-10');
    expect(beforeChange.dailyCaloriesGoal).toBe(2000);
    expect(beforeChange.dailyStepsGoal).toBe(6000);

    const changeDay = await service.findByUserId(user.id, '2026-01-11');
    expect(changeDay.dailyCaloriesGoal).toBe(2500);
    // update() merges partial changes instead of wiping other metrics
    expect(changeDay.dailyStepsGoal).toBe(6000);

    const later = await service.findByUserId(user.id, '2026-02-01');
    expect(later.dailyCaloriesGoal).toBe(2500);
  });

  it('throws when no goal version existed on that day', async () => {
    const user = await createUser(tx);
    await seedVersions(user.id);

    expect(service.findByUserId(user.id, '2025-12-31')).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it('returns the active version when no date is given', async () => {
    const user = await createUser(tx);
    await seedVersions(user.id);

    const current = await service.findByUserId(user.id);
    expect(current.dailyCaloriesGoal).toBe(2500);
    expect(current.endedAt).toBeNull();
  });

  it('resolves day boundaries in the profile time zone', async () => {
    const utcUser = await createUser(tx, { timeZone: 'UTC' });
    const moscowUser = await createUser(tx, { timeZone: 'Europe/Moscow' });

    for (const userId of [utcUser.id, moscowUser.id]) {
      const first = await service.update(userId, { dailyCaloriesGoal: 2000 });
      const second = await service.update(userId, { dailyCaloriesGoal: 2500 });

      // Goal changed at 01:00 on Jan 12 in Moscow (UTC+3) == Jan 11 22:00 UTC.
      await tx
        .update(userGoals)
        .set({
          startedAt: new Date('2026-01-01T00:00:00.000Z'),
          endedAt: new Date('2026-01-11T22:00:00.000Z'),
        })
        .where(eq(userGoals.id, first!.id));

      await tx
        .update(userGoals)
        .set({ startedAt: new Date('2026-01-11T22:00:00.000Z') })
        .where(eq(userGoals.id, second!.id));
    }

    // UTC sees the change on Jan 11, so the new version is selected.
    const utcDay = await service.findByUserId(utcUser.id, '2026-01-11');
    expect(utcDay.dailyCaloriesGoal).toBe(2500);

    // Moscow still treats it as Jan 11, so the old version is selected.
    const moscowDay = await service.findByUserId(moscowUser.id, '2026-01-11');
    expect(moscowDay.dailyCaloriesGoal).toBe(2000);

    const moscowNextDay = await service.findByUserId(
      moscowUser.id,
      '2026-01-12',
    );
    expect(moscowNextDay.dailyCaloriesGoal).toBe(2500);
  });
});

describe('GoalsService.getHistory', () => {
  it('returns one entry per version with the diff against the previous one', async () => {
    const user = await createUser(tx);
    await service.update(user.id, {
      dailyCaloriesGoal: 2100,
      dailyProteinGoal: 150,
    });
    await service.update(user.id, { dailyCaloriesGoal: 2200 });

    const page = await service.getHistory(user.id, { limit: 20 });

    expect(page.items).toHaveLength(2);
    expect(page.nextCursor).toBeNull();

    const [latest, first] = page.items;
    expect(latest?.reason).toBe('user_edit');
    expect(latest?.changes).toEqual([
      { metric: 'dailyCaloriesGoal', from: 2100, to: 2200 },
    ]);
    expect(first?.changes).toEqual(
      expect.arrayContaining([
        { metric: 'dailyCaloriesGoal', from: null, to: 2100 },
        { metric: 'dailyProteinGoal', from: null, to: 150 },
      ]),
    );
  });

  it('keeps frequent edits as separate entries instead of coalescing', async () => {
    const user = await createUser(tx);
    await service.update(user.id, { dailyCaloriesGoal: 2100 });
    await service.update(user.id, { dailyCaloriesGoal: 2200 });
    await service.update(user.id, { dailyCaloriesGoal: 2300 });

    const page = await service.getHistory(user.id, { limit: 20 });

    expect(page.items).toHaveLength(3);
    expect(page.items[0]?.changes).toEqual([
      { metric: 'dailyCaloriesGoal', from: 2200, to: 2300 },
    ]);
    expect(page.items[1]?.changes).toEqual([
      { metric: 'dailyCaloriesGoal', from: 2100, to: 2200 },
    ]);
  });

  it('paginates without skipping or repeating versions', async () => {
    const user = await createUser(tx);

    for (const calories of [2100, 2200, 2300]) {
      await service.update(user.id, { dailyCaloriesGoal: calories });
    }

    const firstPage = await service.getHistory(user.id, { limit: 2 });

    expect(firstPage.items.map((item) => item.goal.dailyCaloriesGoal)).toEqual([
      2300, 2200,
    ]);
    // The oldest visible entry still has its diff, computed from the extra
    // predecessor row fetched beyond the page.
    expect(firstPage.items[1]?.changes).toEqual([
      { metric: 'dailyCaloriesGoal', from: 2100, to: 2200 },
    ]);
    expect(firstPage.nextCursor).toBe(firstPage.items[1]?.id ?? null);

    const secondPage = await service.getHistory(user.id, {
      limit: 2,
      cursor: firstPage.nextCursor!,
    });

    expect(secondPage.items.map((item) => item.goal.dailyCaloriesGoal)).toEqual(
      [2100],
    );
    expect(secondPage.items[0]?.changes).toEqual([
      { metric: 'dailyCaloriesGoal', from: null, to: 2100 },
    ]);
    expect(secondPage.nextCursor).toBeNull();
  });

  it('rejects an unknown cursor', async () => {
    const user = await createUser(tx);

    await expect(
      service.getHistory(user.id, {
        limit: 20,
        cursor: '11111111-1111-4111-8111-111111111111',
      }),
    ).rejects.toBeInstanceOf(BadRequestException);
  });

  it('records target weight, pace and date changes in goal history', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
      targetWeightKg: 80,
      weeklyRateKg: 0.5,
      targetDate: '2026-12-31',
    });

    await service.calculate(user.id, tx, {
      reason: 'initial_calculation',
      trigger: 'initial',
    });
    await tx
      .update(userProfiles)
      .set({
        targetWeightKg: 72,
        weeklyRateKg: 0.7,
        targetDate: '2026-12-20',
      })
      .where(eq(userProfiles.userId, user.id));
    await service.calculate(user.id, tx, {
      reason: 'profile_changed',
      trigger: 'profile_changed',
    });

    const page = await service.getHistory(user.id, { limit: 20 });
    expect(page.items[0]?.planChanges).toEqual(
      expect.arrayContaining([
        { metric: 'targetWeightKg', from: 80, to: 72 },
        { metric: 'weeklyRateKg', from: 0.5, to: 0.7 },
        { metric: 'targetDate', from: '2026-12-31', to: '2026-12-20' },
      ]),
    );
  });

  it('resolves the versions in effect during a day in the profile time zone', async () => {
    const utcUser = await createUser(tx, { timeZone: 'UTC' });
    const tokyoUser = await createUser(tx, { timeZone: 'Asia/Tokyo' });

    for (const userId of [utcUser.id, tokyoUser.id]) {
      await tx.insert(userGoals).values([
        {
          userId,
          dailyCaloriesGoal: 2000,
          source: 'user',
          changeReason: 'user_edit',
          startedAt: new Date('2026-11-09T00:00:00Z'),
          endedAt: new Date('2026-11-10T16:00:00Z'),
        },
        {
          userId,
          dailyCaloriesGoal: 2400,
          source: 'user',
          changeReason: 'user_edit',
          startedAt: new Date('2026-11-10T16:00:00Z'),
          endedAt: null,
        },
      ]);
    }

    const utc = await service.getHistory(utcUser.id, {
      date: '2026-11-10',
      limit: 20,
    });
    expect(utc.items.map((item) => item.goal.dailyCaloriesGoal)).toEqual([
      2400, 2000,
    ]);

    // Tokyo's November 10th ends at 15:00 UTC, before the new version starts.
    const tokyo = await service.getHistory(tokyoUser.id, {
      date: '2026-11-10',
      limit: 20,
    });
    expect(tokyo.items.map((item) => item.goal.dailyCaloriesGoal)).toEqual([
      2000,
    ]);
  });
});

describe('GoalsService preview and manual mode behavior', () => {
  it('preview returns recommended metrics, basis and planned ETA for measurable goal', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
      targetWeightKg: 72,
      weeklyRateKg: null,
      targetDate: null,
    });

    const preview = await service.preview(user.id);

    expect(preview.mode).toBe('auto');
    expect(typeof preview.recommended.dailyCaloriesGoal).toBe('number');
    expect(typeof preview.recommended.dailyProteinGoal).toBe('number');
    expect(preview.calories.paceSource).toBe('recommended_default');
    expect(preview.estimatedCompletion).not.toBeNull();
    expect(preview.estimatedCompletion?.isApproximate).toBe(true);
    expect(typeof preview.estimatedCompletion?.plannedDate).toBe('string');
  });

  it('manual nutrition edit fixes only the selected field', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
      targetWeightKg: 72,
    });

    await service.calculate(user.id);

    const updated = (await service.update(user.id, {
      dailyProteinGoal: 180,
    }))!;

    expect(updated.mode).toBe('auto');
    expect(updated.dailyProteinGoal).toBe(180);
    expect(updated.fixedMetrics).toContain('dailyProteinGoal');
    expect(updated.manualOverrides?.dailyProteinGoal?.value).toBe(180);

    expect(updated.fixedMetrics).not.toContain('dailyCaloriesGoal');
    expect((updated as any).suggestion).toBeUndefined();
    expect((updated as any).suggestedGoals).toBeUndefined();
  });

  it('non-nutrition manual edit fixes only the selected metric', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
    });

    await service.calculate(user.id);

    const updated = (await service.update(user.id, {
      dailyWaterGoal: 4000,
    }))!;

    expect(updated.mode).toBe('auto');
    expect(updated.dailyWaterGoal).toBe(4000);
    expect(updated.fixedMetrics).toContain('dailyWaterGoal');
    expect(updated.manualOverrides?.dailyWaterGoal?.value).toBe(4000);
    expect((updated as any).suggestion).toBeUndefined();
  });

  it('recalculates automatic metrics while preserving manually fixed calories', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
    });

    await service.update(user.id, {
      dailyCaloriesGoal: 2300,
    });

    await tx
      .update(userProfiles)
      .set({ weight: 95, updatedAt: new Date() })
      .where(eq(userProfiles.userId, user.id));

    const recalculated = (await service.calculate(user.id))!;
    const preview = await service.preview(user.id);

    expect(recalculated.mode).toBe('auto');
    expect(recalculated.dailyCaloriesGoal).toBe(2300);
    expect(recalculated.fixedMetrics).toContain('dailyCaloriesGoal');

    expect(recalculated.dailyProteinGoal).toBe(
      preview.suggested.dailyProteinGoal,
    );

    expect((recalculated as any).suggestedGoals).toBeUndefined();
    expect((recalculated as any).suggestion).toBeUndefined();
  });

  it('clearing a manual override removes only the selected fixed metric', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
    });

    await service.update(user.id, {
      dailyCaloriesGoal: 2300,
      dailyProteinGoal: 150,
    });

    const cleared = (await service.clearManualOverride(
      user.id,
      'dailyCaloriesGoal',
    ))!;

    expect(cleared.mode).toBe('auto');

    expect(cleared.fixedMetrics).not.toContain('dailyCaloriesGoal');
    expect(cleared.fixedMetrics).toContain('dailyProteinGoal');

    expect(cleared.manualOverrides?.dailyCaloriesGoal).toBeUndefined();
    expect(cleared.manualOverrides?.dailyProteinGoal?.value).toBe(150);
  });

  it('clears all manual overrides when resetting to automatic', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
    });

    await service.update(user.id, {
      dailyCaloriesGoal: 2300,
      dailyWaterGoal: 4000,
    });

    const preview = await service.preview(user.id);
    const reset = (await service.resetToAutomatic(user.id))!;

    expect(reset.mode).toBe('auto');
    expect(reset.fixedMetrics).toEqual([]);
    expect(reset.manualOverrides).toBeNull();

    expect(reset.dailyCaloriesGoal).toBe(preview.recommended.dailyCaloriesGoal);
  });

  it('keeps goals unchanged when clearing overrides that are already empty', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
    });

    const initial = (await service.calculate(user.id))!;
    const cleared = (await service.clearManualOverrides(user.id))!;

    expect(cleared.fixedMetrics).toEqual([]);
    expect((cleared as any).suggestion).toBeUndefined();
    expect(cleared.dailyCaloriesGoal).toBe(initial.dailyCaloriesGoal);
  });
});

describe('GoalsService.startNewCycle', () => {
  it('starts a maintain cycle with target range and reapplies goals', async () => {
    const user = await createUser(tx);
    await createProfile(tx, user.id, {
      weight: 80,
      height: 170,
      age: 30,
      gender: 'female',
      goal: 'lose',
      activityLevel: 'medium',
      targetWeightKg: 72,
    });
    await service.calculate(user.id);

    const goals = await service.startNewCycle(user.id, {
      action: 'maintain',
      goal: 'maintain',
      targetWeightMinKg: 79,
      targetWeightMaxKg: 81,
      targetWeightKg: 80,
    });

    expect(goals).toBeTruthy();

    const [profile] = await tx
      .select()
      .from(userProfiles)
      .where(eq(userProfiles.userId, user.id));

    expect(profile).toBeTruthy();
    expect(profile!.goal).toBe('maintain');
    expect(Number(profile!.targetWeightMinKg)).toBe(79);
    expect(Number(profile!.targetWeightMaxKg)).toBe(81);
    expect(Number(profile!.targetWeightKg)).toBe(80);
  });
});
