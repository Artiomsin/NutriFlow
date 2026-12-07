import { roundNutrition } from '../common/nutrition/precision';
import type { GoalMetrics } from './personalization/types';

/** One quick adjustment changes the calorie target by at most this much. */
export const MICRO_STEP_KCAL = 100;

/**
 * Lower bound of the cumulative quick-adjustment offset. Several quick
 * adjustments may stack, but their total must stay small enough to remain a
 * correction of the formula-based plan rather than a hidden new plan.
 */
export const MICRO_MIN_TOTAL_OFFSET_KCAL = 100;

/** Upper bound of the cumulative quick-adjustment offset. */
export const MICRO_MAX_TOTAL_OFFSET_KCAL = 200;

/**
 * A quick adjustment is stored as a calorie offset relative to the
 * profile-calculated plan. Keeping it in `appliedBasis` lets later
 * recalculations re-apply the same correction instead of silently dropping it.
 */
export function microOffsetFromBasis(basis: unknown): number {
  if (!basis || typeof basis !== 'object') return 0;
  const value = (basis as Record<string, unknown>).microOffsetKcal;
  return typeof value === 'number' && Number.isFinite(value) ? value : 0;
}

/**
 * Maximum cumulative offset allowed on top of the formula-based plan: 10% of
 * the base calorie target, clamped to a sane absolute range. This prevents
 * repeated quick adjustments from walking the target far away from the plan.
 */
export function maxMicroOffsetKcal(baseCalories: number): number {
  if (!Number.isFinite(baseCalories) || baseCalories <= 0) {
    return MICRO_MAX_TOTAL_OFFSET_KCAL;
  }
  return Math.min(
    MICRO_MAX_TOTAL_OFFSET_KCAL,
    Math.max(MICRO_MIN_TOTAL_OFFSET_KCAL, Math.round(baseCalories * 0.1)),
  );
}

export function clampMicroOffsetKcal(
  offsetKcal: number,
  baseCalories: number,
): number {
  const cap = maxMicroOffsetKcal(baseCalories);
  return Math.max(-cap, Math.min(cap, offsetKcal));
}

/**
 * Applies a cumulative quick-adjustment offset to nutrition metrics. The
 * offset is capped and clamped to the safe calorie range, so a stale or
 * hostile value can never push the plan outside safe bounds. Macro targets are
 * scaled proportionally because the quick adjustment only changes nutrition.
 */
export function applyMicroOffset(
  metrics: GoalMetrics,
  offsetKcal: number,
  bounds: { minSafeCalories: number; maxSafeCalories: number },
): { metrics: GoalMetrics; offsetKcal: number } {
  const base = metrics.dailyCaloriesGoal;
  if (!offsetKcal || base == null || base <= 0) {
    return { metrics, offsetKcal: 0 };
  }

  const cappedOffset = clampMicroOffsetKcal(offsetKcal, base);
  if (!cappedOffset) return { metrics, offsetKcal: 0 };

  const target = roundNutrition(
    Math.min(
      Math.max(base + cappedOffset, bounds.minSafeCalories),
      bounds.maxSafeCalories,
    ),
  );
  const effectiveOffset = roundNutrition(target - base);
  if (effectiveOffset === 0) return { metrics, offsetKcal: 0 };

  const ratio = target / base;
  const scale = (value: number | null | undefined) =>
    value == null ? null : roundNutrition(value * ratio);

  return {
    metrics: {
      ...metrics,
      dailyCaloriesGoal: target,
      dailyProteinGoal: scale(metrics.dailyProteinGoal),
      dailyFatGoal: scale(metrics.dailyFatGoal),
      dailyCarbsGoal: scale(metrics.dailyCarbsGoal),
    },
    offsetKcal: effectiveOffset,
  };
}
