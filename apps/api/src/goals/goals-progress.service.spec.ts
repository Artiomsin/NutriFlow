import { afterEach, describe, expect, it, mock, setSystemTime } from 'bun:test';

import { GoalsProgressService } from './goals-progress.service';
import type { Db } from '../db/db';

function makeSelectChain(result: any[]) {
  const chain: any = {};
  chain.from = mock(() => chain);
  chain.where = mock(() => chain);
  chain.orderBy = mock(() => chain);
  chain.limit = mock(async () => result);
  chain.then = (resolve: any, reject: any) =>
    Promise.resolve(result).then(resolve, reject);
  return chain;
}

function makeUpdateChain(result: any[] = []) {
  const chain: any = {};
  chain.set = mock(() => chain);
  chain.where = mock(async () => result);
  chain.returning = mock(async () => result);
  chain.then = (resolve: any, reject: any) =>
    Promise.resolve(result).then(resolve, reject);
  return chain;
}

function makeDb(options: { selects: any[][]; updates?: any[][] }) {
  const selects = [...options.selects];
  const updates = [...(options.updates ?? [])];
  return {
    select: mock(() => makeSelectChain(selects.length ? selects.shift()! : [])),
    update: mock(() => makeUpdateChain(updates.length ? updates.shift()! : [])),
  } as unknown as Db;
}

function profile(overrides: Record<string, unknown> = {}) {
  return {
    userId: 'u1',
    timeZone: 'UTC',
    goal: 'lose',
    weeklyRateKg: 0.5,
    targetWeightKg: 75,
    weight: 82,
    height: 180,
    age: 30,
    gender: 'male',
    activityLevel: 'medium',
    goalStartedAt: new Date('2026-11-01T00:00:00Z'),
    targetDate: null,
    microSnoozeUntil: null,
    ...overrides,
  };
}

function activeGoal(overrides: Record<string, unknown> = {}) {
  return {
    id: 'g1',
    userId: 'u1',
    dailyCaloriesGoal: 2000,
    dailyProteinGoal: 150,
    dailyFatGoal: 65,
    dailyCarbsGoal: 220,
    dailyWaterGoal: 2500,
    dailyStepsGoal: 8000,
    dailyActiveCaloriesGoal: 400,
    weeklyWorkoutsGoal: 3,
    weeklyWorkoutMinutesGoal: 150,
    nightlySleepMinMinutes: 420,
    nightlySleepMaxMinutes: 540,
    mode: 'auto',
    changeReason: 'initial',
    startedAt: new Date('2026-11-01T00:00:00Z'),
    endedAt: null,
    fixedMetrics: [],
    manualOverrides: {},
    appliedBasis: {},
    ...overrides,
  };
}

function weightRows() {
  // 14-day period ending 2026-12-05 (today fixed). Trend ~ -0.34 kg/week.
  return [
    { date: '2026-11-22', weightKg: 82.0 },
    { date: '2026-11-24', weightKg: 81.9 },
    { date: '2026-11-26', weightKg: 81.8 },
    { date: '2026-11-28', weightKg: 81.7 },
    { date: '2026-11-30', weightKg: 81.6 },
    { date: '2026-12-02', weightKg: 81.5 },
    { date: '2026-12-04', weightKg: 81.45 },
    { date: '2026-12-05', weightKg: 81.4 },
  ];
}

function summaryRows() {
  const dates = [
    '2026-11-26',
    '2026-11-27',
    '2026-11-28',
    '2026-11-29',
    '2026-11-30',
    '2026-12-01',
    '2026-12-02',
    '2026-12-03',
    '2026-12-04',
    '2026-12-05',
  ];
  return dates.map((date) => ({
    date,
    calories: 1950,
    protein: 145,
    fat: 62,
    carbs: 215,
  }));
}

function baseSelects(
  overrides: {
    profile?: any;
    goal?: any;
    weights?: any[];
    summaries?: any[];
    activity?: any[];
    workouts?: any[];
    sleep?: any[];
    goalVersions?: any[];
    microRows?: any[];
    pendingRecs?: any[];
  } = {},
) {
  return [
    [overrides.profile ?? profile()],
    [overrides.goal ?? activeGoal()],
    overrides.weights ?? weightRows(),
    overrides.summaries ?? summaryRows(),
    overrides.activity ?? [],
    overrides.workouts ?? [],
    overrides.sleep ?? [],
    overrides.goalVersions ?? [],
    overrides.microRows ?? [],
    overrides.pendingRecs ?? [],
  ];
}

describe('GoalsProgressService.getWeeklyProgress', () => {
  afterEach(() => {
    setSystemTime();
  });

  it('returns a micro adjustment when data is sufficient and no blockers apply', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const db = makeDb({ selects: baseSelects() });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.status).toBe('slightly_off');
    expect(result.personalizationPending).toBe(false);
    expect(result.microAdjustment).not.toBeNull();
    expect(result.recommendation.canApply).toBe(true);
    expect(result.recommendation.kind).toBe('micro');
    expect(result.recommendation.nextAvailableAt).toBeNull();
    expect(result.metrics.fatAdherence).not.toBeNull();
    expect(result.metrics.carbsAdherence).not.toBeNull();
  });

  it('blocks micro when a non-expired personalization recommendation is pending', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const db = makeDb({
      selects: baseSelects({
        pendingRecs: [
          {
            id: 'r1',
            status: 'pending',
            createdAt: new Date('2026-12-04T00:00:00Z'),
            expiresAt: new Date('2026-12-12T00:00:00Z'),
          },
        ],
      }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.personalizationPending).toBe(true);
    expect(result.microAdjustment).toBeNull();
    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.kind).toBe('plan');
  });

  it('blocks micro during cooldown and reports nextAvailableAt', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const lastMicroAt = new Date('2026-12-03T10:00:00Z'); // 2 days ago, cooldown 7 days
    const db = makeDb({
      selects: baseSelects({
        microRows: [
          {
            startedAt: lastMicroAt,
            changeReason: 'micro_adjust_plan',
            appliedBasis: { microAdjustment: true },
          },
        ],
      }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.microAdjustment).not.toBeNull();
    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.nextAvailableAt).toBe(
      new Date(lastMicroAt.getTime() + 7 * 24 * 60 * 60 * 1000).toISOString(),
    );
  });

  it('blocks micro when frequency cap is reached and reports nextAvailableAt from oldest counted row', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const rows = [
      {
        startedAt: new Date('2026-12-04T00:00:00Z'),
        changeReason: 'micro_adjust_plan',
        appliedBasis: { microAdjustment: true },
      },
      {
        startedAt: new Date('2026-12-01T00:00:00Z'),
        changeReason: 'micro_adjust_plan',
        appliedBasis: { microAdjustment: true },
      },
      {
        startedAt: new Date('2026-11-28T00:00:00Z'),
        changeReason: 'micro_adjust_plan',
        appliedBasis: { microAdjustment: true },
      },
      {
        startedAt: new Date('2026-11-20T00:00:00Z'),
        changeReason: 'micro_adjust_plan',
        appliedBasis: { microAdjustment: true },
      },
    ];
    const db = makeDb({ selects: baseSelects({ microRows: rows }) });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.recommendation.canApply).toBe(false);
    // Oldest counted (4th) + 30 days
    expect(result.recommendation.nextAvailableAt).toBe(
      new Date(
        rows[3]!.startedAt.getTime() + 30 * 24 * 60 * 60 * 1000,
      ).toISOString(),
    );
  });

  it('blocks micro when snoozed and reports snooze time as nextAvailableAt', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const snoozedUntil = new Date('2026-12-10T12:00:00Z');
    const db = makeDb({
      selects: baseSelects({
        profile: profile({ microSnoozeUntil: snoozedUntil }),
      }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.microAdjustment).not.toBeNull();
    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.nextAvailableAt).toBe(
      snoozedUntil.toISOString(),
    );
  });

  it('uses the later of cooldown and snooze for nextAvailableAt', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const lastMicroAt = new Date('2026-12-04T10:00:00Z'); // cooldown until Dec 11
    const snoozedUntil = new Date('2026-12-09T12:00:00Z'); // snooze until Dec 9 (earlier)
    const db = makeDb({
      selects: baseSelects({
        profile: profile({ microSnoozeUntil: snoozedUntil }),
        microRows: [
          {
            startedAt: lastMicroAt,
            changeReason: 'micro_adjust_plan',
            appliedBasis: { microAdjustment: true },
          },
        ],
      }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.nextAvailableAt).toBe(
      new Date(lastMicroAt.getTime() + 7 * 24 * 60 * 60 * 1000).toISOString(),
    );
  });

  it('blocks tightening micro when protein is low, but keeps fat/carbs as soft warnings', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const lowMacroSummaries = summaryRows().map((r) => ({
      ...r,
      calories: 1950, // good calorie adherence
      protein: 60, // low protein adherence
      fat: 20, // low fat adherence
      carbs: 80, // low carbs adherence
    }));
    const db = makeDb({
      selects: baseSelects({ summaries: lowMacroSummaries }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    // Protein low guard prevents tightening (calorie cut) micro.
    expect(result.microAdjustment).toBeNull();
    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.microBlockReason).toBe('protein_low_guard');

    // Macro warnings are still surfaced as soft signal.
    expect(result.recommendation.macroWarnings).toEqual([
      'protein_low',
      'fat_low',
      'carbs_low',
    ]);
    expect(result.recommendation.macroWarningText).toContain(
      'Macro consistency is low',
    );
  });
  it('blocks tightening micro when protein is consistently low (protein guard)', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const db = makeDb({
      selects: baseSelects({
        summaries: summaryRows().map((r) => ({ ...r, protein: 80 })), // ~53% of 150g
      }),
    });
    const service = new GoalsProgressService(db);

    const result = await service.getWeeklyProgress('u1', 14);

    expect(result.microAdjustment).toBeNull();
    expect(result.recommendation.canApply).toBe(false);
    expect(result.recommendation.microBlockReason).toBe('protein_low_guard');
    expect(result.recommendation.text).toContain(
      'Protein has been consistently low',
    );
    expect(result.recommendation.macroWarningText).toContain('protein');
  });
});

describe('GoalsProgressService.snoozeMicroAdjustment', () => {
  afterEach(() => {
    setSystemTime();
  });

  it('stores snooze until now + days and clamps days', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const updateChain = makeUpdateChain([]);
    const db = {
      select: mock(() => makeSelectChain([])),
      update: mock(() => updateChain),
    } as unknown as Db;
    const service = new GoalsProgressService(db);

    const result = await service.snoozeMicroAdjustment('u1', 7);

    expect(result.days).toBe(7);
    expect(result.snoozedUntil).toBe('2026-12-12T12:00:00.000Z');
    expect((db.update as any).mock.calls.length).toBe(1);
    expect((updateChain.set as any).mock.calls.length).toBe(1);
    const setArg = (updateChain.set as any).mock.calls[0][0];
    expect(setArg.microSnoozeUntil.toISOString()).toBe(
      '2026-12-12T12:00:00.000Z',
    );
  });

  it('clamps snooze days to max 30', async () => {
    setSystemTime(new Date('2026-12-05T12:00:00Z'));
    const db = {
      select: mock(() => makeSelectChain([])),
      update: mock(() => makeUpdateChain([])),
    } as unknown as Db;
    const service = new GoalsProgressService(db);

    const result = await service.snoozeMicroAdjustment('u1', 999);
    expect(result.days).toBe(30);
  });
});
