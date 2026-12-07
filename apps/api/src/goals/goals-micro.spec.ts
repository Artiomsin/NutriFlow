import { describe, expect, it } from 'bun:test';

import {
  MICRO_MAX_TOTAL_OFFSET_KCAL,
  MICRO_MIN_TOTAL_OFFSET_KCAL,
  applyMicroOffset,
  clampMicroOffsetKcal,
  maxMicroOffsetKcal,
  microOffsetFromBasis,
} from './goals-micro';
import type { GoalMetrics } from './personalization/types';

function metrics(calories: number): GoalMetrics {
  return {
    dailyCaloriesGoal: calories,
    dailyProteinGoal: 120,
    dailyFatGoal: 60,
    dailyCarbsGoal: 200,
    dailyWaterGoal: 2000,
    dailyStepsGoal: 8000,
    dailyActiveCaloriesGoal: 500,
    weeklyWorkoutsGoal: 3,
    weeklyWorkoutMinutesGoal: 150,
    nightlySleepMinMinutes: 420,
    nightlySleepMaxMinutes: 540,
  };
}

describe('goals-micro', () => {
  it('caps the total offset between 100 and 200 kcal', () => {
    expect(maxMicroOffsetKcal(800)).toBe(MICRO_MIN_TOTAL_OFFSET_KCAL);
    expect(maxMicroOffsetKcal(1500)).toBe(150);
    expect(maxMicroOffsetKcal(2000)).toBe(200);
    expect(maxMicroOffsetKcal(4000)).toBe(MICRO_MAX_TOTAL_OFFSET_KCAL);
  });

  it('clamps a cumulative offset to the plan-relative cap', () => {
    expect(clampMicroOffsetKcal(-400, 2000)).toBe(-200);
    expect(clampMicroOffsetKcal(120, 1500)).toBe(120);
    expect(clampMicroOffsetKcal(400, 1500)).toBe(150);
  });

  it('reads and ignores malformed basis values', () => {
    expect(microOffsetFromBasis({ microOffsetKcal: -100 })).toBe(-100);
    expect(microOffsetFromBasis({ microOffsetKcal: 'nope' })).toBe(0);
    expect(microOffsetFromBasis(null)).toBe(0);
  });

  it('applies a capped offset and scales macros proportionally', () => {
    const result = applyMicroOffset(metrics(2000), -400, {
      minSafeCalories: 1200,
      maxSafeCalories: 3000,
    });

    expect(result.offsetKcal).toBe(-200);
    expect(result.metrics.dailyCaloriesGoal).toBe(1800);
    expect(result.metrics.dailyProteinGoal).toBe(108);
  });

  it('drops an offset that cannot move the target inside safe bounds', () => {
    const result = applyMicroOffset(metrics(1200), -100, {
      minSafeCalories: 1200,
      maxSafeCalories: 3000,
    });

    expect(result.offsetKcal).toBe(0);
    expect(result.metrics.dailyCaloriesGoal).toBe(1200);
  });

  it('never applies more than the cap on top of a fresh base plan', () => {
    const result = applyMicroOffset(metrics(2200), 200, {
      minSafeCalories: 1200,
      maxSafeCalories: 3000,
    });

    expect(result.offsetKcal).toBe(200);
    expect(result.metrics.dailyCaloriesGoal).toBe(2400);
  });
});
