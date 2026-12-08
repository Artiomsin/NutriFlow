import { describe, expect, it, mock } from 'bun:test';
import { GUARDS_METADATA } from '@nestjs/common/constants';

import { JwtAuthGuard } from '../auth/jwt.guard';
import type { AuthPayload } from '../auth/types/auth.types';
import { GoalsController } from './goals.controller';
import type { GoalsService } from './goals.service';
import type { GoalPersonalizationService } from './personalization/goal-personalization.service';
import type { GoalsProgressService } from './goals-progress.service';

function setup() {
  const goalsService = {
    findByUserId: mock(async () => ({ userId: 'user-1' })),
    getHistory: mock(async () => ({ items: [], nextCursor: null })),
    update: mock(async () => ({ userId: 'user-1' })),
    calculate: mock(async () => ({ userId: 'user-1' })),
    resetToAutomatic: mock(async () => ({ userId: 'user-1' })),
    preview: mock(async () => ({ recommended: {} })),
    previewDraft: mock(async () => ({ recommended: {} })),
    applySuggestion: mock(async () => ({ userId: 'user-1' })),
    dismissSuggestion: mock(async () => ({ userId: 'user-1' })),
    clearManualOverrides: mock(async () => ({ userId: 'user-1' })),
    clearManualOverride: mock(async () => ({ userId: 'user-1' })),
    startNewCycle: mock(async () => ({ userId: 'user-1' })),
    applyGoalMetrics: mock(async () => ({ userId: 'user-1' })),
  };
  const personalizationService = {
    personalize: mock(async () => ({ status: 'insufficient_data' })),
    getPersonalizationState: mock(async () => ({ pending: null })),
    acceptRecommendation: mock(async () => ({ ok: true })),
    dismissRecommendation: mock(async () => ({ dismissed: true })),
  };
  const progressService = {
    getWeeklyProgress: mock(async () => ({
      status: 'insufficient_data',
      recommendation: {
        nothingToChange: true,
        action: 'collect_data',
        suggestedAdjustment: null,
      },
    })),
    clearMicroSnooze: mock(async () => undefined),
    logMicroApplied: mock(async () => undefined),
    snoozeMicroAdjustment: mock(async () => ({
      snoozedUntil: '2026-12-12T00:00:00.000Z',
      days: 7,
    })),
  };

  return {
    controller: new GoalsController(
      goalsService as unknown as GoalsService,
      personalizationService as unknown as GoalPersonalizationService,
      progressService as unknown as GoalsProgressService,
    ),
    goalsService,
    personalizationService,
    progressService,
  };
}

const user = { userId: 'user-1', sessionId: 's-1' } as AuthPayload;
const recId = '11111111-1111-4111-8111-111111111111';

describe('GoalsController', () => {
  it('is guarded by JwtAuthGuard', () => {
    const guards = Reflect.getMetadata(GUARDS_METADATA, GoalsController);
    expect(guards).toContain(JwtAuthGuard);
  });

  it('delegates goal reads and writes to GoalsService', async () => {
    const { controller, goalsService } = setup();

    await controller.findMe(user, {});
    await controller.findMe(user, { date: '2026-11-08' });

    await controller.previewDraft({
      weight: 80,
      height: 180,
      age: 30,
      gender: 'male',
      goal: 'lose',
      activityLevel: 'medium',
    });
    await controller.update(user, { dailyCaloriesGoal: 2200 });
    await controller.calculate(user);
    await controller.resetToAutomatic(user);
    await controller.goalHistory(user, { limit: 20 });
    await controller.goalHistory(user, {
      date: '2026-11-08',
      limit: 20,
    });

    expect(goalsService.findByUserId).toHaveBeenNthCalledWith(
      1,
      'user-1',
      undefined,
    );
    expect(goalsService.findByUserId).toHaveBeenNthCalledWith(
      2,
      'user-1',
      '2026-11-08',
    );

    expect(goalsService.previewDraft).toHaveBeenCalledWith({
      weight: 80,
      height: 180,
      age: 30,
      gender: 'male',
      goal: 'lose',
      activityLevel: 'medium',
    });
    expect(goalsService.update).toHaveBeenCalledWith('user-1', {
      dailyCaloriesGoal: 2200,
    });
    expect(goalsService.calculate).toHaveBeenCalledWith('user-1', undefined, {
      reason: 'recalculate_requested',
      trigger: 'recalculate_requested',
    });
    expect(goalsService.resetToAutomatic).toHaveBeenCalledWith('user-1');
    expect(goalsService.getHistory).toHaveBeenNthCalledWith(1, 'user-1', {
      limit: 20,
    });
    expect(goalsService.getHistory).toHaveBeenNthCalledWith(2, 'user-1', {
      date: '2026-11-08',
      limit: 20,
    });
  });

  it('delegates personalization to GoalPersonalizationService', async () => {
    const { controller, personalizationService } = setup();
    await controller.personalize(user);
    await controller.personalizationState(user);
    await controller.acceptRecommendation(user, recId);
    await controller.dismissRecommendation(user, recId);

    expect(personalizationService.personalize).toHaveBeenCalledWith('user-1');
    expect(personalizationService.getPersonalizationState).toHaveBeenCalledWith(
      'user-1',
    );
    expect(personalizationService.acceptRecommendation).toHaveBeenCalledWith(
      'user-1',
      recId,
    );
    expect(personalizationService.dismissRecommendation).toHaveBeenCalledWith(
      'user-1',
      recId,
    );
  });

  it('delegates suggestion and manual-override actions', async () => {
    const { controller, goalsService } = setup();
    await controller.applySuggestion(user, {
      metrics: ['dailyCaloriesGoal'],
    } as any);
    await controller.dismissSuggestion(user);
    await controller.clearManualOverrides(user);
    await controller.clearManualOverride(user, {
      metric: 'dailyCaloriesGoal',
    } as any);

    expect(goalsService.applySuggestion).toHaveBeenCalledWith('user-1', [
      'dailyCaloriesGoal',
    ]);
    expect(goalsService.dismissSuggestion).toHaveBeenCalledWith('user-1');
    expect(goalsService.clearManualOverrides).toHaveBeenCalledWith('user-1');
    expect(goalsService.clearManualOverride).toHaveBeenCalledWith(
      'user-1',
      'dailyCaloriesGoal',
    );
  });

  it('delegates new cycle and progress', async () => {
    const { controller, goalsService, progressService } = setup();
    await controller.startNewCycle(user, { action: 'maintain' } as any);
    await controller.progress(user, { days: 14 } as any);

    expect(goalsService.startNewCycle).toHaveBeenCalledWith('user-1', {
      action: 'maintain',
    });
    expect(progressService.getWeeklyProgress).toHaveBeenCalledWith(
      'user-1',
      14,
    );
  });

  it('omits plan-level suggestedAdjustment from public progress response', async () => {
    const { controller, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      reason: 'rate',
      period: { start: '2026-01-01', end: '2026-01-14', days: 14 },
      recommendation: {
        action: 'adjust_plan',
        nothingToChange: false,
        canApply: true,
        kind: 'micro',
        suggestedAdjustment: {
          metrics: { dailyCaloriesGoal: 1800 },
          diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 1800 }],
        },
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2100 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2100 }],
      },
    })) as any;

    const result = await controller.progress(user, { days: 14 } as any);

    expect(progressService.getWeeklyProgress).toHaveBeenCalledWith(
      'user-1',
      14,
    );
    expect((result as any).recommendation.suggestedAdjustment).toBeUndefined();
    expect((result as any).recommendation.kind).toBe('micro');
    expect((result as any).microAdjustment.metrics.dailyCaloriesGoal).toBe(
      2100,
    );
  });

  it('applies quick progress adjustment when metrics match current adjustment', async () => {
    const { controller, goalsService, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      reason: 'rate',
      period: { start: '2026-01-01', end: '2026-01-14', days: 14 },
      recommendation: {
        action: 'adjust_plan',
        nothingToChange: false,
        canApply: true,
        suggestedAdjustment: null,
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2100 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2100 }],
      },
    })) as any;

    await controller.applyProgressAdjustment(
      user,
      { days: 14 } as any,
      { metrics: { dailyCaloriesGoal: 2100 } } as any,
    );

    expect(goalsService.applyGoalMetrics).toHaveBeenCalledWith(
      'user-1',
      { dailyCaloriesGoal: 2100 },
      expect.objectContaining({ reason: 'micro_adjust_plan' }),
    );
  });

  it('applies a quick adjustment even when the plan itself needs no change', async () => {
    const { controller, goalsService, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      reason: 'rate',
      period: { start: '2026-01-01', end: '2026-01-14', days: 14 },
      recommendation: {
        action: 'none',
        nothingToChange: true,
        canApply: true,
        suggestedAdjustment: null,
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2100 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2100 }],
      },
    })) as any;

    await controller.applyProgressAdjustment(
      user,
      { days: 14 } as any,
      undefined,
    );

    expect(goalsService.applyGoalMetrics).toHaveBeenCalledWith(
      'user-1',
      { dailyCaloriesGoal: 2100 },
      expect.objectContaining({ reason: 'micro_adjustment' }),
    );
  });

  it('delegates preview to GoalsService', async () => {
    const { controller, goalsService } = setup();
    await controller.preview(user);
    expect(goalsService.preview).toHaveBeenCalledWith('user-1');
  });

  it('throws when progress apply has no quick adjustment', async () => {
    const { controller, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'on_track',
      recommendation: {
        nothingToChange: true,
        canApply: false,
        suggestedAdjustment: null,
      },
      microAdjustment: null,
    })) as any;

    await expect(
      controller.applyProgressAdjustment(user, { days: 14 } as any, undefined),
    ).rejects.toThrow('No quick adjustment to apply');
  });

  it('throws when only a plan-level adjustment is available', async () => {
    const { controller, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'off_track',
      recommendation: {
        action: 'slow_down',
        nothingToChange: false,
        canApply: false,
        suggestedAdjustment: {
          metrics: { dailyCaloriesGoal: 2300 },
          diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2300 }],
        },
      },
      microAdjustment: null,
    })) as any;

    await expect(
      controller.applyProgressAdjustment(user, { days: 14 } as any, undefined),
    ).rejects.toThrow('No quick adjustment to apply');
  });

  it('rejects a quick adjustment while a plan review is pending', async () => {
    const { controller, goalsService, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      personalizationPending: true,
      recommendation: {
        action: 'adjust_plan',
        nothingToChange: false,
        canApply: false,
        personalizationPending: true,
        suggestedAdjustment: null,
      },
      microAdjustment: null,
    })) as any;

    await expect(
      controller.applyProgressAdjustment(user, { days: 14 } as any, undefined),
    ).rejects.toThrow('A plan review is pending');

    expect(goalsService.applyGoalMetrics).not.toHaveBeenCalled();
  });

  it('throws when quick adjustment is cooling down', async () => {
    const { controller, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      recommendation: {
        action: 'adjust_plan',
        nothingToChange: false,
        canApply: false,
        nextAvailableAt: '2026-02-01T00:00:00.000Z',
        suggestedAdjustment: null,
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2100 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2100 }],
      },
    })) as any;

    await expect(
      controller.applyProgressAdjustment(user, { days: 14 } as any, undefined),
    ).rejects.toThrow('Quick adjustment is not available yet');
  });

  it('throws on stale progress apply metrics mismatch', async () => {
    const { controller, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'slightly_off',
      reason: 'rate',
      period: { start: '2026-01-01', end: '2026-01-14', days: 14 },
      recommendation: {
        action: 'adjust_plan',
        nothingToChange: false,
        canApply: true,
        suggestedAdjustment: null,
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2100 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2100 }],
      },
    })) as any;

    await expect(
      controller.applyProgressAdjustment(
        user,
        { days: 14 } as any,
        { metrics: { dailyCaloriesGoal: 9999 } } as any,
      ),
    ).rejects.toThrow();
  });

  it('applies quick progress adjustment without confirmation payload', async () => {
    const { controller, goalsService, progressService } = setup();
    progressService.getWeeklyProgress = mock(async () => ({
      status: 'off_track',
      reason: 'rate',
      period: { start: '2026-01-01', end: '2026-01-14', days: 14 },
      recommendation: {
        action: 'slow_down',
        nothingToChange: false,
        canApply: true,
        suggestedAdjustment: {
          metrics: { dailyCaloriesGoal: 2300 },
          diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2300 }],
        },
      },
      microAdjustment: {
        metrics: { dailyCaloriesGoal: 2300 },
        diff: [{ metric: 'dailyCaloriesGoal', from: 2200, to: 2300 }],
      },
    })) as any;

    await controller.applyProgressAdjustment(
      user,
      { days: 14 } as any,
      undefined,
    );

    expect(goalsService.applyGoalMetrics).toHaveBeenCalledWith(
      'user-1',
      { dailyCaloriesGoal: 2300 },
      expect.objectContaining({ reason: 'micro_slow_down' }),
    );
  });

  it('delegates applySuggestion with undefined metrics', async () => {
    const { controller, goalsService } = setup();
    await controller.applySuggestion(user, undefined as any);
    expect(goalsService.applySuggestion).toHaveBeenCalledWith(
      'user-1',
      undefined,
    );
  });
});
