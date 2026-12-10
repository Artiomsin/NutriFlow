import { Inject, Injectable, NotFoundException } from '@nestjs/common';
import {
  and,
  desc,
  eq,
  gt,
  gte,
  isNull,
  like,
  lt,
  lte,
  or,
  sql,
} from 'drizzle-orm';
import type { Db } from '../db/db';
import { DB } from '../db/db.module';
import { userProfiles } from '../db/schema/userProfiles';
import { userGoals } from '../db/schema/userGoals';
import { goalRecommendations } from '../db/schema/goalRecommendations';
import { goalProgressEvents } from '../db/schema/goalProgressEvents';
import { weightLogs } from '../db/schema/weightLogs';
import { dailySummary } from '../db/schema/dailySummary';
import { dailyActivity } from '../db/schema/dailyActivity';
import { userWorkouts } from '../db/schema/userWorkouts';
import { userSleep } from '../db/schema/userSleep';
import { formatDateInTimeZone, zonedDayRange } from '../common/time/user-date';
import { roundNutrition } from '../common/nutrition/precision';
import { rowToGoalMetrics } from './goals-history';
import {
  buildSuggestedGoalPlan,
  calculateRecommendedMetrics,
  mapProfileRowToInput,
  type GoalProfileInput,
} from './goals-calculation';
import { diffGoalMetrics } from './goal-versions';
import { maxMicroOffsetKcal, microOffsetFromBasis } from './goals-micro';
import type { GoalMetrics, SuggestedGoalPlan } from './personalization/types';

type ProgressStatus =
  | 'on_track'
  | 'slightly_off'
  | 'off_track'
  | 'insufficient_data';
type ProgressReason = 'rate' | 'adherence' | 'both' | 'data';
type RecommendedAction =
  | 'none'
  | 'collect_data'
  | 'adjust_plan'
  | 'ease_plan'
  | 'slow_down';
type ProgressDirection = 'ok' | 'too_slow' | 'too_fast' | 'drift' | 'unknown';

const MICRO_ADJUSTMENT_INTERVAL_DAYS = 7;
const MICRO_ADJUSTMENT_WINDOW_DAYS = 30;
const MICRO_ADJUSTMENT_MAX_PER_WINDOW = 4;
const MICRO_ADJUSTMENT_MAX_RATE_DELTA_KG = 0.5;
const MICRO_ADJUSTMENT_STEP_KCAL = 100;
const DAY_MS = 24 * 60 * 60 * 1000;

function toDateStrInTz(date: Date, timeZone: string): string {
  return formatDateInTimeZone(date, timeZone);
}

function addDays(dateStr: string, days: number): string {
  const d = new Date(`${dateStr}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function mean(values: number[]): number | null {
  if (values.length === 0) return null;
  return values.reduce((s, v) => s + v, 0) / values.length;
}

function linearTrendKgPerWeek(
  points: { date: string; weightKg: number }[],
): number | null {
  if (points.length < 2) return null;
  const sorted = [...points].sort((a, b) => a.date.localeCompare(b.date));
  const startMs = Date.parse(`${sorted[0]!.date}T00:00:00Z`);
  const xs = sorted.map(
    (p) => (Date.parse(`${p.date}T00:00:00Z`) - startMs) / 86400000,
  );
  const ys = sorted.map((p) => p.weightKg);
  const n = xs.length;
  const meanX = xs.reduce((s, x) => s + x, 0) / n;
  const meanY = ys.reduce((s, y) => s + y, 0) / n;
  let num = 0;
  let den = 0;
  for (let i = 0; i < n; i++) {
    num += (xs[i]! - meanX) * (ys[i]! - meanY);
    den += (xs[i]! - meanX) ** 2;
  }
  if (den === 0) return null;
  return (num / den) * 7;
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

@Injectable()
export class GoalsProgressService {
  constructor(@Inject(DB) private readonly db: Db) {}

  async getWeeklyProgress(userId: string, days = 14) {
    const periodDays = clamp(Math.round(days), 7, 30);
    const [profile] = await this.db
      .select()
      .from(userProfiles)
      .where(eq(userProfiles.userId, userId))
      .limit(1);
    if (!profile) throw new NotFoundException('Profile not found');

    const [activeGoal] = await this.db
      .select()
      .from(userGoals)
      .where(and(eq(userGoals.userId, userId), isNull(userGoals.endedAt)))
      .orderBy(desc(userGoals.startedAt))
      .limit(1);
    if (!activeGoal) throw new NotFoundException('Goals not found');

    const tz = profile.timeZone || 'UTC';
    const today = toDateStrInTz(new Date(), tz);
    const periodStart = addDays(today, -(periodDays - 1));
    const periodEnd = today;

    const periodStartRange = zonedDayRange(periodStart, tz);
    const periodEndRange = zonedDayRange(periodEnd, tz);

    const [
      weightRows,
      summaryRows,
      activityRows,
      workoutRows,
      sleepRows,
      goalVersionRows,
      microRows,
      pendingRecommendationRows,
    ] = await Promise.all([
      this.db
        .select({ date: weightLogs.entryDate, weightKg: weightLogs.weightKg })
        .from(weightLogs)
        .where(
          and(
            eq(weightLogs.userId, userId),
            gte(weightLogs.entryDate, periodStart),
            lte(weightLogs.entryDate, periodEnd),
          ),
        ),
      this.db
        .select({
          date: dailySummary.date,
          calories: dailySummary.totalCalories,
          protein: dailySummary.totalProtein,
          fat: dailySummary.totalFat,
          carbs: dailySummary.totalCarbs,
        })
        .from(dailySummary)
        .where(
          and(
            eq(dailySummary.userId, userId),
            gte(dailySummary.date, periodStart),
            lte(dailySummary.date, periodEnd),
          ),
        ),
      this.db
        .select({ date: dailyActivity.date })
        .from(dailyActivity)
        .where(
          and(
            eq(dailyActivity.userId, userId),
            gte(dailyActivity.date, periodStart),
            lte(dailyActivity.date, periodEnd),
          ),
        ),
      this.db
        .select({ date: userWorkouts.localDate })
        .from(userWorkouts)
        .where(
          and(
            eq(userWorkouts.userId, userId),
            gte(userWorkouts.localDate, periodStart),
            lte(userWorkouts.localDate, periodEnd),
          ),
        ),
      this.db
        .select({
          date: userSleep.localDate,
          asleepSeconds: userSleep.asleepSeconds,
        })
        .from(userSleep)
        .where(
          and(
            eq(userSleep.userId, userId),
            gte(userSleep.localDate, periodStart),
            lte(userSleep.localDate, periodEnd),
          ),
        ),
      this.db
        .select()
        .from(userGoals)
        .where(
          and(
            eq(userGoals.userId, userId),
            lt(userGoals.startedAt, periodEndRange.end),
            or(
              isNull(userGoals.endedAt),
              gt(userGoals.endedAt, periodStartRange.start),
            )!,
          ),
        )
        .orderBy(desc(userGoals.startedAt)),
      this.db
        .select({
          startedAt: userGoals.startedAt,
          changeReason: userGoals.changeReason,
        })
        .from(userGoals)
        .where(
          and(
            eq(userGoals.userId, userId),
            like(userGoals.changeReason, 'micro_%'),
            gte(
              userGoals.startedAt,
              new Date(Date.now() - MICRO_ADJUSTMENT_WINDOW_DAYS * DAY_MS),
            ),
          ),
        )
        .orderBy(desc(userGoals.startedAt))
        .limit(10),
      this.db
        .select({ id: goalRecommendations.id })
        .from(goalRecommendations)
        .where(
          and(
            eq(goalRecommendations.userId, userId),
            eq(goalRecommendations.status, 'pending'),
            gt(goalRecommendations.expiresAt, new Date()),
          ),
        )
        .limit(1),
    ]);

    const weights = weightRows.map((r) => ({
      date: r.date,
      weightKg: Number(r.weightKg),
    }));
    const nutritionDays = summaryRows
      .filter((r) => r.calories != null && Number(r.calories) > 0)
      .map((r) => ({
        date: r.date,
        calories: Number(r.calories ?? 0),
        protein: r.protein == null ? null : Number(r.protein),
        fat: r.fat == null ? null : Number(r.fat),
        carbs: r.carbs == null ? null : Number(r.carbs),
      }));

    const weighInsCount = weights.length;
    const loggedDaysCount = nutritionDays.length;
    const activityDaysCount = new Set(activityRows.map((r) => r.date)).size;
    const workoutDaysCount = new Set(workoutRows.map((r) => r.date)).size;
    const sleepNightsCount = sleepRows.filter(
      (r) => r.asleepSeconds != null,
    ).length;

    const sufficient = weighInsCount >= 3 && loggedDaysCount >= 4;

    const applied = rowToGoalMetrics(activeGoal);
    const goalVersions =
      goalVersionRows.length > 0 ? goalVersionRows : [activeGoal];

    const findGoalForDate = (dateStr: string): GoalMetrics => {
      const { start, end } = zonedDayRange(dateStr, tz);
      const match = goalVersions.find(
        (g) => g.startedAt < end && (g.endedAt == null || g.endedAt > start),
      );
      return rowToGoalMetrics(match ?? activeGoal);
    };

    let daysInCalorieRange = 0;
    let daysInProteinRange = 0;
    let daysInFatRange = 0;
    let daysInCarbsRange = 0;
    let calorieTargetDays = 0;
    let proteinTargetDays = 0;
    let fatTargetDays = 0;
    let carbsTargetDays = 0;
    for (const day of nutritionDays) {
      const dayGoal = findGoalForDate(day.date);
      const calorieTarget = dayGoal.dailyCaloriesGoal ?? null;
      const proteinTarget = dayGoal.dailyProteinGoal ?? null;
      const fatTarget = dayGoal.dailyFatGoal ?? null;
      const carbsTarget = dayGoal.dailyCarbsGoal ?? null;
      if (calorieTarget && calorieTarget > 0) {
        calorieTargetDays++;
        const diff = Math.abs(day.calories - calorieTarget);
        if (diff <= calorieTarget * 0.1) daysInCalorieRange++;
      }
      if (proteinTarget && proteinTarget > 0 && day.protein != null) {
        proteinTargetDays++;
        if (day.protein >= proteinTarget * 0.9) daysInProteinRange++;
      }
      if (fatTarget && fatTarget > 0 && day.fat != null) {
        fatTargetDays++;
        const diff = Math.abs(day.fat - fatTarget);
        if (diff <= fatTarget * 0.1) daysInFatRange++;
      }
      if (carbsTarget && carbsTarget > 0 && day.carbs != null) {
        carbsTargetDays++;
        const diff = Math.abs(day.carbs - carbsTarget);
        if (diff <= carbsTarget * 0.1) daysInCarbsRange++;
      }
    }
    const calorieAdherence =
      calorieTargetDays > 0 ? daysInCalorieRange / calorieTargetDays : null;
    const proteinAdherence =
      proteinTargetDays > 0 ? daysInProteinRange / proteinTargetDays : null;
    const fatAdherence =
      fatTargetDays > 0 ? daysInFatRange / fatTargetDays : null;
    const carbsAdherence =
      carbsTargetDays > 0 ? daysInCarbsRange / carbsTargetDays : null;
    const avgCalories = mean(nutritionDays.map((d) => d.calories));
    const avgProtein = mean(
      nutritionDays.map((d) => d.protein).filter((v): v is number => v != null),
    );
    const avgFat = mean(
      nutritionDays.map((d) => d.fat).filter((v): v is number => v != null),
    );
    const avgCarbs = mean(
      nutritionDays.map((d) => d.carbs).filter((v): v is number => v != null),
    );
    const calorieTarget = applied.dailyCaloriesGoal ?? null;
    const proteinTarget = applied.dailyProteinGoal ?? null;
    const fatTarget = applied.dailyFatGoal ?? null;
    const carbsTarget = applied.dailyCarbsGoal ?? null;

    const actualRateKgPerWeek = linearTrendKgPerWeek(weights);
    const profileGoal =
      (profile.goal as 'lose' | 'gain' | 'maintain' | null) ?? 'maintain';

    // Target rate: prefer explicit profile pace, else derive rough default expectation.
    let targetRateKgPerWeek: number | null = null;
    let targetRateSource: 'profile' | 'derived' | 'maintain' | 'unknown';
    if (profileGoal === 'maintain') {
      targetRateKgPerWeek = 0;
      targetRateSource = 'maintain';
    } else if (profile.weeklyRateKg != null) {
      const mag = Math.abs(Number(profile.weeklyRateKg));
      targetRateKgPerWeek = profileGoal === 'lose' ? -mag : mag;
      targetRateSource = 'profile';
    } else if (profile.targetWeightKg != null && profile.weight != null) {
      const delta = Number(profile.targetWeightKg) - Number(profile.weight);
      if (
        (profileGoal === 'lose' && delta < 0) ||
        (profileGoal === 'gain' && delta > 0)
      ) {
        // If no date, assume a moderate default pace as reference target.
        const mag = profileGoal === 'lose' ? 0.5 : 0.25;
        targetRateKgPerWeek = profileGoal === 'lose' ? -mag : mag;
        targetRateSource = 'derived';
      } else {
        targetRateKgPerWeek = profileGoal === 'lose' ? -0.5 : 0.25;
        targetRateSource = 'derived';
      }
    } else {
      targetRateKgPerWeek =
        profileGoal === 'lose' ? -0.5 : profileGoal === 'gain' ? 0.25 : 0;
      targetRateSource = 'derived';
    }

    const rateDelta =
      actualRateKgPerWeek != null && targetRateKgPerWeek != null
        ? actualRateKgPerWeek - targetRateKgPerWeek
        : null;

    const B_OK = 0.15;
    const B_OFF = 0.3;

    let status: ProgressStatus;
    let reason: ProgressReason;
    let adherenceLevel: 'high' | 'medium' | 'low' | 'unknown' = 'unknown';
    if (calorieAdherence != null) {
      adherenceLevel =
        calorieAdherence >= 0.7
          ? 'high'
          : calorieAdherence < 0.5
            ? 'low'
            : 'medium';
    }

    // Soft macro signals (warning-only). They do NOT trigger or block micro
    // adjustments to avoid noisy recommendations; calories/trend remain primary.
    const macroWarnings: string[] = [];
    const minMacroDays = 5;
    if (
      proteinTargetDays >= minMacroDays &&
      proteinAdherence != null &&
      proteinAdherence < 0.7
    ) {
      macroWarnings.push('protein_low');
    }
    if (
      fatTargetDays >= minMacroDays &&
      fatAdherence != null &&
      fatAdherence < 0.6
    ) {
      macroWarnings.push('fat_low');
    }
    if (
      carbsTargetDays >= minMacroDays &&
      carbsAdherence != null &&
      carbsAdherence < 0.6
    ) {
      macroWarnings.push('carbs_low');
    }

    let direction: ProgressDirection = 'unknown';
    if (sufficient && rateDelta != null) {
      const abs = Math.abs(rateDelta);
      if (profileGoal === 'maintain') {
        direction = abs <= B_OK ? 'ok' : 'drift';
      } else if (profileGoal === 'lose') {
        if (abs <= B_OK) direction = 'ok';
        else if (rateDelta > B_OK)
          direction = 'too_slow'; // less negative than target
        else direction = 'too_fast'; // more negative than target
      } else {
        if (abs <= B_OK) direction = 'ok';
        else if (rateDelta < -B_OK)
          direction = 'too_slow'; // less positive than target
        else direction = 'too_fast';
      }

      if (direction === 'ok') {
        status = adherenceLevel === 'low' ? 'slightly_off' : 'on_track';
        reason = adherenceLevel === 'low' ? 'adherence' : 'rate';
      } else if (Math.abs(rateDelta) > B_OFF) {
        status = 'off_track';
        reason =
          adherenceLevel === 'high' || adherenceLevel === 'medium'
            ? 'rate'
            : 'both';
      } else {
        status = 'slightly_off';
        reason =
          adherenceLevel === 'low'
            ? 'both'
            : adherenceLevel === 'high'
              ? 'rate'
              : 'both';
      }
    } else if (!sufficient) {
      status = 'insufficient_data';
      reason = 'data';
    } else {
      status = 'insufficient_data';
      reason = 'data';
    }

    // Recommendation action aligned with agreed logic
    let action: RecommendedAction = 'none';
    let recommendationText = 'Everything is on track. No changes needed.';
    let suggestedAdjustment: {
      metrics: GoalMetrics;
      diff: ReturnType<typeof diffGoalMetrics>;
      note?: string;
      basis?: Record<string, unknown>;
      suggestedPlan?: SuggestedGoalPlan | null;
    } | null = null;

    const profileInput = mapProfileRowToInput(profile);

    const buildRateAdjustment = (
      newRateKgPerWeek: number | null,
      note?: string,
    ) => {
      if (!profileInput) return null;
      const persistedRateKgPerWeek =
        newRateKgPerWeek == null
          ? null
          : Math.round(newRateKgPerWeek * 100) / 100;
      const adjustedProfile = {
        ...profileInput,
        weeklyRateKg: persistedRateKgPerWeek,
      };
      const calc = calculateRecommendedMetrics(adjustedProfile);
      const diff = diffGoalMetrics(applied, calc.metrics);
      if (diff.length === 0) return null;
      const safetyNote = calc.calories.limitedBySafety
        ? 'Limited by safe calorie bounds.'
        : undefined;
      return {
        metrics: calc.metrics,
        diff,
        note: note ?? safetyNote,
        basis: {
          previousWeeklyRateKg: profile.weeklyRateKg ?? null,
          newWeeklyRateKg: persistedRateKgPerWeek,
          paceSource: calc.calories.paceSource,
          dailyDeltaKcal: calc.calories.dailyDeltaKcal,
          warnings: calc.calories.warnings,
        },
        suggestedPlan: profileInput
          ? buildSuggestedGoalPlan(profileInput, persistedRateKgPerWeek, today)
          : null,
      };
    };

    if (status === 'insufficient_data') {
      action = 'collect_data';
      recommendationText =
        'Not enough data for a reliable conclusion. Keep logging your weight (>= 3 times per period) and nutrition (>= 4 days). No plan changes for now.';
    } else if (status === 'on_track') {
      action = 'none';
      recommendationText =
        'Everything is on track. Your trend and adherence are within the expected range.';
    } else if (direction === 'too_fast') {
      action = 'slow_down';
      recommendationText =
        'Your weight is changing faster than planned. Consider adjusting the plan to a safer, more sustainable pace.';
      const currentMag =
        profile.weeklyRateKg != null
          ? Math.abs(Number(profile.weeklyRateKg))
          : targetRateKgPerWeek
            ? Math.abs(targetRateKgPerWeek)
            : profileGoal === 'lose'
              ? 0.5
              : 0.25;
      const saferMag = Math.max(
        profileGoal === 'lose' ? 0.25 : 0.1,
        currentMag * 0.8,
      );
      suggestedAdjustment = buildRateAdjustment(
        saferMag,
        'Pace eased for better safety and sustainability.',
      );
    } else if (direction === 'too_slow' || direction === 'drift') {
      if (adherenceLevel === 'high') {
        action = 'adjust_plan';
        recommendationText =
          'Your pace is consistently off plan despite good adherence. A moderate adjustment within safe limits may help.';
        const baseMag =
          profile.weeklyRateKg != null
            ? Math.abs(Number(profile.weeklyRateKg))
            : targetRateKgPerWeek
              ? Math.abs(targetRateKgPerWeek)
              : profileGoal === 'lose'
                ? 0.5
                : profileGoal === 'gain'
                  ? 0.25
                  : 0;
        let newMag: number;
        if (profileGoal === 'lose') newMag = clamp(baseMag + 0.1, 0.25, 1.0);
        else if (profileGoal === 'gain')
          newMag = clamp(baseMag + 0.1, 0.1, 0.5);
        else newMag = 0;
        suggestedAdjustment =
          profileGoal === 'maintain'
            ? buildRateAdjustment(
                0,
                'A small adjustment to return to maintenance.',
              )
            : buildRateAdjustment(
                newMag,
                'A moderate pace adjustment within safe limits.',
              );
      } else {
        action = 'ease_plan';
        recommendationText =
          'The plan may be hard to follow at your current adherence. Consider easing the goal (a more realistic pace/calorie target) instead of tightening it.';
        const easedMag =
          profileGoal === 'lose' ? 0.25 : profileGoal === 'gain' ? 0.1 : null;
        suggestedAdjustment = buildRateAdjustment(
          easedMag,
          'Plan eased to make it easier to follow.',
        );
      }
    } else if (status === 'slightly_off' || status === 'off_track') {
      if (adherenceLevel === 'low') {
        action = 'ease_plan';
        recommendationText =
          'Adherence is low. Consider easing the goal and focusing on consistency.';
        const easedMag =
          profileGoal === 'lose' ? 0.25 : profileGoal === 'gain' ? 0.1 : null;
        suggestedAdjustment = buildRateAdjustment(
          easedMag,
          'Plan eased to make it easier to follow.',
        );
      } else {
        action = 'none';
        recommendationText =
          'There are small deviations, but no clear persistent issue. Keep monitoring.';
      }
    }

    // A quick adjustment is a small calorie/macro correction inside the
    // current plan. Plan-level changes (pace, target date) stay in the
    // personalization flow, which owns their cooldown and audit trail.
    const microCooldownMs = MICRO_ADJUSTMENT_INTERVAL_DAYS * DAY_MS;
    const microWindowMs = MICRO_ADJUSTMENT_WINDOW_DAYS * DAY_MS;
    const lastMicroAt = microRows[0]?.startedAt ?? null;
    const microCooldownActive =
      lastMicroAt != null &&
      Date.now() - lastMicroAt.getTime() < microCooldownMs;
    const microFrequencyExceeded =
      microRows.length >= MICRO_ADJUSTMENT_MAX_PER_WINDOW;
    // Only a non-expired pending recommendation counts. An expired row is
    // treated as gone even before the personalization worker marks it.
    const personalizationPending = pendingRecommendationRows.length > 0;
    const rawSnoozeUntil = profile.microSnoozeUntil;
    const microSnoozedUntil =
      rawSnoozeUntil instanceof Date
        ? rawSnoozeUntil
        : rawSnoozeUntil
          ? new Date(rawSnoozeUntil)
          : null;
    const microSnoozed =
      microSnoozedUntil != null &&
      !Number.isNaN(microSnoozedUntil.getTime()) &&
      microSnoozedUntil.getTime() > Date.now();
    let microAdjustment: {
      metrics: GoalMetrics;
      diff: ReturnType<typeof diffGoalMetrics>;
      note?: string;
    } | null = this.buildMicroAdjustment({
      status,
      direction,
      adherenceLevel,
      sufficient,
      profileGoal,
      profileInput,
      applied,
      rateDelta,
      actualRateKgPerWeek,
      currentOffsetKcal: microOffsetFromBasis(activeGoal.appliedBasis),
    });

    // Tell the client the earliest moment a next quick adjustment is allowed,
    // whichever limit (per-adjustment cooldown or rolling frequency cap) is
    // reached last.
    const microAvailableTimes: number[] = [];
    if (microCooldownActive && lastMicroAt) {
      microAvailableTimes.push(lastMicroAt.getTime() + microCooldownMs);
    }
    if (microFrequencyExceeded) {
      const oldestCounted =
        microRows[MICRO_ADJUSTMENT_MAX_PER_WINDOW - 1]?.startedAt ?? null;
      if (oldestCounted) {
        microAvailableTimes.push(oldestCounted.getTime() + microWindowMs);
      }
    }
    if (microSnoozed && microSnoozedUntil) {
      microAvailableTimes.push(microSnoozedUntil.getTime());
    }
    const microNextAvailableAt =
      microAvailableTimes.length > 0
        ? new Date(Math.max(...microAvailableTimes)).toISOString()
        : null;
    let canApplyMicro =
      microAdjustment != null &&
      !microCooldownActive &&
      !microFrequencyExceeded &&
      !microSnoozed;

    // A pending plan review owns the next change: do not offer or apply a
    // quick correction until the user accepts or dismisses the recommendation.
    if (personalizationPending) {
      microAdjustment = null;
      canApplyMicro = false;
    }

    const macroWarningText =
      macroWarnings.length > 0
        ? 'Macro consistency is low (' +
          macroWarnings
            .map((w) =>
              w === 'protein_low'
                ? 'protein'
                : w === 'fat_low'
                  ? 'fat'
                  : 'carbs',
            )
            .join(', ') +
          '). Focus on macro balance; calorie adjustment remains the primary signal.'
        : null;

    const proteinLowGuard =
      microAdjustment != null &&
      (microAdjustment.metrics.dailyCaloriesGoal ?? 0) <
        (applied.dailyCaloriesGoal ?? 0) &&
      loggedDaysCount >= 7 &&
      (applied.dailyProteinGoal ?? 0) > 0 &&
      proteinAdherence != null &&
      proteinAdherence < 0.75;
    const proteinLowGuardDeltaKcal =
      proteinLowGuard && microAdjustment
        ? roundNutrition(
            (microAdjustment.metrics.dailyCaloriesGoal ?? 0) -
              (applied.dailyCaloriesGoal ?? 0),
          )
        : null;

    if (proteinLowGuard) {
      microAdjustment = null;
      canApplyMicro = false;
    }

    if (microAdjustment && macroWarningText) {
      microAdjustment = {
        ...microAdjustment,
        note: [microAdjustment.note, macroWarningText]
          .filter((v): v is string => Boolean(v && v.trim()))
          .join(' '),
      };
    }

    const microBlockReason = personalizationPending
      ? 'pending_personalization'
      : microSnoozed
        ? 'snoozed'
        : microCooldownActive
          ? 'cooldown'
          : microFrequencyExceeded
            ? 'frequency_cap'
            : proteinLowGuard
              ? 'protein_low_guard'
              : microAdjustment
                ? 'none'
                : status === 'insufficient_data'
                  ? 'insufficient_data'
                  : 'no_adjustment';

    const progressEventName =
      !microAdjustment && !proteinLowGuard
        ? 'micro_evaluated'
        : canApplyMicro
          ? 'micro_suggested'
          : 'micro_blocked';

    await this.logProgressEvent(userId, progressEventName, {
      periodDays,
      status,
      reason,
      direction,
      microPresent: microAdjustment != null || proteinLowGuard,
      microCanApply: canApplyMicro,
      microBlockReason,
      pendingPersonalization: personalizationPending,
      nextAvailableAt: microAdjustment ? microNextAvailableAt : null,
      currentCaloriesGoal: applied.dailyCaloriesGoal ?? null,
      proposedCaloriesGoal: microAdjustment?.metrics.dailyCaloriesGoal ?? null,
      deltaKcal:
        microAdjustment?.metrics.dailyCaloriesGoal != null &&
        applied.dailyCaloriesGoal != null
          ? roundNutrition(
              microAdjustment.metrics.dailyCaloriesGoal -
                applied.dailyCaloriesGoal,
            )
          : proteinLowGuardDeltaKcal,
      payload: {
        calorieAdherence,
        proteinAdherence,
        fatAdherence,
        carbsAdherence,
        actualRateKgPerWeek,
        targetRateKgPerWeek,
        rateDeltaKgPerWeek: rateDelta,
        macroWarnings,
        proteinLowGuard,
      },
    });

    // Keep the plan-level suggestion in the response: personalization uses it
    // to decide whether a fuller plan review is warranted. The progress card
    // presents it as a secondary "review plan" action when a quick adjustment
    // is available at the same time.
    if (microAdjustment) {
      recommendationText = canApplyMicro
        ? 'There is a small deviation from the plan. You can adjust calories and macros without changing pace or target date.'
        : 'The small deviation remains. You can apply the next quick adjustment later.';
    }

    if (proteinLowGuard) {
      recommendationText =
        'Protein has been consistently low. Keep calories steady for now and prioritize protein before tightening.';
    }

    if (personalizationPending) {
      recommendationText =
        'A plan recommendation is ready. Review it in Goals to apply or dismiss it.';
    }

    const targetWeightMinKg =
      (profile as any).targetWeightMinKg == null
        ? null
        : Number((profile as any).targetWeightMinKg);
    const targetWeightMaxKg =
      (profile as any).targetWeightMaxKg == null
        ? null
        : Number((profile as any).targetWeightMaxKg);

    const achievement = this.detectGoalAchievement({
      profileGoal,
      targetWeightKg:
        profile.targetWeightKg == null ? null : Number(profile.targetWeightKg),
      targetWeightMinKg,
      targetWeightMaxKg,
      weights,
      actualRateKgPerWeek,
      sufficient,
    });

    const progressToTarget = (() => {
      const target =
        profile.targetWeightKg == null ? null : Number(profile.targetWeightKg);
      const currentTrendWeight = achievement.trendWeightKg;
      if (currentTrendWeight == null) return null;
      if (profileGoal === 'maintain') {
        const min = targetWeightMinKg;
        const max = targetWeightMaxKg;
        if (min != null && max != null) {
          const inRange =
            currentTrendWeight >= min && currentTrendWeight <= max;
          const belowRange = currentTrendWeight < min;
          const aboveRange = currentTrendWeight > max;
          const distanceToRangeKg = belowRange
            ? Math.round((min - currentTrendWeight) * 10) / 10
            : aboveRange
              ? Math.round((currentTrendWeight - max) * 10) / 10
              : 0;
          return {
            mode: 'range' as const,
            targetWeightMinKg: min,
            targetWeightMaxKg: max,
            targetWeightKg: target,
            currentTrendWeightKg: currentTrendWeight,
            deltaKg:
              Math.round(((min + max) / 2 - currentTrendWeight) * 10) / 10,
            inRange,
            belowRange,
            aboveRange,
            distanceToRangeKg,
          };
        }
        if (target == null) return null;
        const diff = Math.abs(currentTrendWeight - target);
        return {
          mode: 'anchor' as const,
          targetWeightKg: target,
          currentTrendWeightKg: currentTrendWeight,
          deltaKg: Math.round((target - currentTrendWeight) * 10) / 10,
          inRange: diff <= 1.0,
          toleranceKg: 1.0,
        };
      }
      if (target == null) return null;
      return {
        targetWeightKg: target,
        currentTrendWeightKg: currentTrendWeight,
        remainingKg: Math.round((target - currentTrendWeight) * 10) / 10,
      };
    })();

    const estimatedCompletion = (() => {
      const target =
        profile.targetWeightKg == null ? null : Number(profile.targetWeightKg);
      const currentTrendWeight = achievement.trendWeightKg;
      if (
        !sufficient ||
        target == null ||
        currentTrendWeight == null ||
        profileGoal === 'maintain'
      ) {
        return null;
      }

      const remainingToTarget = target - currentTrendWeight; // signed: lose negative, gain positive
      const distance = Math.abs(remainingToTarget);
      if (distance < 0.1) {
        return {
          plannedDate: periodEnd,
          byTrendDate: periodEnd,
          basis: 'already_at_target_by_trend',
        };
      }

      const calcEta = (rateKgPerWeek: number | null): string | null => {
        if (
          rateKgPerWeek == null ||
          !Number.isFinite(rateKgPerWeek) ||
          rateKgPerWeek === 0
        )
          return null;
        // Rate must move toward target.
        if (remainingToTarget < 0 && rateKgPerWeek >= 0) return null; // need to lose, but not losing
        if (remainingToTarget > 0 && rateKgPerWeek <= 0) return null; // need to gain, but not gaining
        const weeks = distance / Math.abs(rateKgPerWeek);
        if (!Number.isFinite(weeks) || weeks > 520) return null; // cap at ~10 years to avoid nonsense
        const days = Math.ceil(weeks * 7);
        return addDays(periodEnd, days);
      };

      const plannedDate = calcEta(targetRateKgPerWeek);
      const byTrendDate = calcEta(actualRateKgPerWeek);
      if (!plannedDate && !byTrendDate) return null;

      return {
        plannedDate, // ETA if user follows target pace
        byTrendDate, // ETA if current trend continues
        remainingKg: Math.round(remainingToTarget * 10) / 10,
        actualRateKgPerWeek,
        targetRateKgPerWeek,
        isApproximate: true,
      };
    })();

    return {
      period: {
        start: periodStart,
        end: periodEnd,
        days: periodDays,
        timeZone: tz,
      },
      status,
      reason,
      direction,
      confidence: sufficient
        ? weighInsCount >= 5 && loggedDaysCount >= 7
          ? 'high'
          : 'medium'
        : 'low',
      metrics: {
        actualRateKgPerWeek,
        targetRateKgPerWeek,
        targetRateSource,
        rateDeltaKgPerWeek: rateDelta,
        weighInsCount,
        loggedDaysCount,
        activityDaysCount,
        workoutDaysCount,
        sleepNightsCount,
        calorieAdherence,
        proteinAdherence,
        fatAdherence,
        carbsAdherence,
        avgCalories,
        avgProtein,
        avgFat,
        avgCarbs,
        calorieTarget,
        proteinTarget,
        fatTarget,
        carbsTarget,
      },
      recommendation: {
        action,
        text: recommendationText,
        nothingToChange:
          !personalizationPending &&
          action === 'none' &&
          microAdjustment == null &&
          suggestedAdjustment == null,
        suggestedAdjustment,
        canApply: canApplyMicro,
        kind: personalizationPending
          ? 'plan'
          : microAdjustment
            ? 'micro'
            : suggestedAdjustment
              ? 'plan'
              : null,
        nextAvailableAt: microAdjustment ? microNextAvailableAt : null,
        personalizationPending,
        macroWarnings,
        macroWarningText,
        microBlockReason,
      },
      microAdjustment,
      personalizationPending,
      microOffsetKcal: microOffsetFromBasis(activeGoal.appliedBasis),
      lastMicroAppliedAt: lastMicroAt ? lastMicroAt.toISOString() : null,
      achievement,
      progressToTarget,
      estimatedCompletion,
      appliedGoals: applied,
      goal: {
        type: profileGoal,
        targetWeightKg: profile.targetWeightKg ?? null,
        weeklyRateKg: profile.weeklyRateKg ?? null,
        targetDate: profile.targetDate ?? null,
        goalStartedAt: profile.goalStartedAt
          ? profile.goalStartedAt.toISOString()
          : null,
        mode: (activeGoal.mode as string | null) ?? 'auto',
      },
    };
  }

  private async logProgressEvent(
    userId: string,
    eventName: string,
    data: {
      source?: string;
      screen?: string | null;
      periodDays?: number | null;
      status?: string | null;
      reason?: string | null;
      direction?: string | null;
      microPresent?: boolean | null;
      microCanApply?: boolean | null;
      microBlockReason?: string | null;
      pendingPersonalization?: boolean | null;
      nextAvailableAt?: string | null;
      currentCaloriesGoal?: number | null;
      proposedCaloriesGoal?: number | null;
      deltaKcal?: number | null;
      payload?: Record<string, unknown> | null;
    },
  ) {
    try {
      const autoEvents = new Set([
        'micro_suggested',
        'micro_blocked',
        'micro_evaluated',
      ]);
      if (autoEvents.has(eventName)) {
        const [last] = await this.db
          .select({
            createdAt: goalProgressEvents.createdAt,
            eventName: goalProgressEvents.eventName,
            periodDays: goalProgressEvents.periodDays,
            status: goalProgressEvents.status,
            reason: goalProgressEvents.reason,
            microCanApply: goalProgressEvents.microCanApply,
            microBlockReason: goalProgressEvents.microBlockReason,
            pendingPersonalization: goalProgressEvents.pendingPersonalization,
            nextAvailableAt: goalProgressEvents.nextAvailableAt,
          })
          .from(goalProgressEvents)
          .where(eq(goalProgressEvents.userId, userId))
          .orderBy(desc(goalProgressEvents.createdAt))
          .limit(1);

        const nextAvailableMs = data.nextAvailableAt
          ? new Date(data.nextAvailableAt).getTime()
          : null;
        const lastNextMs = last?.nextAvailableAt
          ? new Date(last.nextAvailableAt).getTime()
          : null;
        const sameSignature =
          last &&
          last.eventName === eventName &&
          (last.periodDays ?? null) === (data.periodDays ?? null) &&
          (last.status ?? null) === (data.status ?? null) &&
          (last.reason ?? null) === (data.reason ?? null) &&
          (last.microCanApply ?? null) === (data.microCanApply ?? null) &&
          (last.microBlockReason ?? null) === (data.microBlockReason ?? null) &&
          (last.pendingPersonalization ?? null) ===
            (data.pendingPersonalization ?? null) &&
          lastNextMs === nextAvailableMs;
        const fresh =
          last?.createdAt &&
          Date.now() - new Date(last.createdAt).getTime() < 6 * 60 * 60 * 1000;
        if (sameSignature && fresh) return;
      }

      await this.db.insert(goalProgressEvents).values({
        userId,
        eventName,
        source: data.source ?? 'api',
        screen: data.screen ?? null,
        periodDays: data.periodDays ?? null,
        status: data.status ?? null,
        reason: data.reason ?? null,
        direction: data.direction ?? null,
        microPresent: data.microPresent ?? null,
        microCanApply: data.microCanApply ?? null,
        microBlockReason: data.microBlockReason ?? null,
        pendingPersonalization: data.pendingPersonalization ?? null,
        nextAvailableAt: data.nextAvailableAt
          ? new Date(data.nextAvailableAt)
          : null,
        currentCaloriesGoal: data.currentCaloriesGoal ?? null,
        proposedCaloriesGoal: data.proposedCaloriesGoal ?? null,
        deltaKcal: data.deltaKcal ?? null,
        payload: data.payload ?? null,
      });
    } catch {
      // Observability must not break the main user flow.
    }
  }

  async logPreviewSuggestionEvent(
    userId: string,
    eventName: 'preview_suggestion_applied' | 'preview_suggestion_dismissed',
    payload?: Record<string, unknown> | null,
  ) {
    await this.logProgressEvent(userId, eventName, {
      source: 'goals_plan',
      screen: 'GoalPlanView',
      payload: payload ?? null,
    });
  }

  async snoozeMicroAdjustment(userId: string, days = 7) {
    const safeDays = clamp(Math.round(days), 1, 30);
    const until = new Date(Date.now() + safeDays * DAY_MS);
    await this.db
      .update(userProfiles)
      .set({ microSnoozeUntil: until, updatedAt: new Date() })
      .where(eq(userProfiles.userId, userId));
    await this.logProgressEvent(userId, 'micro_snoozed', {
      microCanApply: false,
      microBlockReason: 'snoozed',
      nextAvailableAt: until.toISOString(),
      payload: { snoozeDays: safeDays },
    });
    return { snoozedUntil: until.toISOString(), days: safeDays };
  }

  async clearMicroSnooze(userId: string) {
    await this.db
      .update(userProfiles)
      .set({ microSnoozeUntil: null, updatedAt: new Date() })
      .where(eq(userProfiles.userId, userId));
  }

  async getProgressEventSummary(days = 30) {
    const safeDays = clamp(Math.round(days), 1, 90);
    const rows = await this.db.execute(sql`
      SELECT
        event_name,
        COALESCE(micro_block_reason, 'none') AS micro_block_reason,
        COUNT(*)::int AS count
      FROM app.goal_progress_events
      WHERE created_at >= now() - (${safeDays} * interval '1 day')
      GROUP BY event_name, COALESCE(micro_block_reason, 'none')
      ORDER BY count DESC, event_name ASC
    `);
    return { days: safeDays, items: rows.rows ?? [] };
  }

  async logMicroApplied(
    userId: string,
    data: {
      periodDays?: number | null;
      status?: string | null;
      currentCaloriesGoal?: number | null;
      proposedCaloriesGoal?: number | null;
      deltaKcal?: number | null;
    },
  ) {
    await this.logProgressEvent(userId, 'micro_apply_success', {
      periodDays: data.periodDays ?? null,
      status: data.status ?? null,
      microPresent: true,
      microCanApply: true,
      microBlockReason: 'none',
      pendingPersonalization: false,
      currentCaloriesGoal: data.currentCaloriesGoal ?? null,
      proposedCaloriesGoal: data.proposedCaloriesGoal ?? null,
      deltaKcal: data.deltaKcal ?? null,
    });
  }

  private buildMicroAdjustment(args: {
    status: ProgressStatus;
    direction: ProgressDirection;
    adherenceLevel: 'high' | 'medium' | 'low' | 'unknown';
    sufficient: boolean;
    profileGoal: 'lose' | 'gain' | 'maintain';
    profileInput: GoalProfileInput | null;
    applied: GoalMetrics;
    rateDelta: number | null;
    actualRateKgPerWeek: number | null;
    currentOffsetKcal: number;
  }): {
    metrics: GoalMetrics;
    diff: ReturnType<typeof diffGoalMetrics>;
  } | null {
    const {
      status,
      direction,
      adherenceLevel,
      sufficient,
      profileGoal,
      profileInput,
      applied,
      rateDelta,
      actualRateKgPerWeek,
      currentOffsetKcal,
    } = args;

    if (!sufficient || !profileInput) return null;
    if (status !== 'slightly_off' && status !== 'off_track') return null;
    if (direction === 'unknown') return null;
    if (
      rateDelta != null &&
      Math.abs(rateDelta) > MICRO_ADJUSTMENT_MAX_RATE_DELTA_KG
    ) {
      return null;
    }

    const currentCalories = applied.dailyCaloriesGoal;
    if (currentCalories == null || currentCalories <= 0) return null;

    let deltaKcal = 0;
    if (adherenceLevel === 'low') {
      // The plan is hard to follow: make it slightly easier instead of
      // tightening it. This is the "not coping" case.
      deltaKcal =
        profileGoal === 'lose'
          ? MICRO_ADJUSTMENT_STEP_KCAL
          : profileGoal === 'gain'
            ? -MICRO_ADJUSTMENT_STEP_KCAL
            : 0;
    } else if (direction === 'too_fast') {
      deltaKcal =
        profileGoal === 'lose'
          ? MICRO_ADJUSTMENT_STEP_KCAL
          : profileGoal === 'gain'
            ? -MICRO_ADJUSTMENT_STEP_KCAL
            : 0;
    } else if (direction === 'too_slow') {
      deltaKcal =
        profileGoal === 'lose'
          ? -MICRO_ADJUSTMENT_STEP_KCAL
          : profileGoal === 'gain'
            ? MICRO_ADJUSTMENT_STEP_KCAL
            : 0;
    } else if (direction === 'drift' && actualRateKgPerWeek != null) {
      deltaKcal =
        actualRateKgPerWeek > 0
          ? -MICRO_ADJUSTMENT_STEP_KCAL
          : MICRO_ADJUSTMENT_STEP_KCAL;
    }

    if (deltaKcal === 0) return null;

    // Quick adjustments stack, so cap the total offset relative to the
    // formula-based plan. If the next step would exceed the cap, do not offer
    // a partial step: the user should review the plan instead.
    const baseCalories = currentCalories - currentOffsetKcal;
    if (baseCalories <= 0) return null;
    const cumulativeOffsetKcal = currentOffsetKcal + deltaKcal;
    if (Math.abs(cumulativeOffsetKcal) > maxMicroOffsetKcal(baseCalories)) {
      return null;
    }

    const targetCalories = roundNutrition(currentCalories + deltaKcal);
    const calculation = calculateRecommendedMetrics(profileInput);
    if (
      targetCalories < calculation.calories.minSafeCalories ||
      targetCalories > calculation.calories.maxSafeCalories
    ) {
      return null;
    }

    const maxStep = Math.max(
      MICRO_ADJUSTMENT_STEP_KCAL,
      roundNutrition(currentCalories * 0.1),
    );
    if (Math.abs(targetCalories - currentCalories) > maxStep) return null;

    const ratio = targetCalories / currentCalories;
    const scale = (value: number | null | undefined) =>
      value == null ? null : roundNutrition(value * ratio);

    const metrics: GoalMetrics = {
      ...applied,
      dailyCaloriesGoal: targetCalories,
      dailyProteinGoal: scale(applied.dailyProteinGoal),
      dailyFatGoal: scale(applied.dailyFatGoal),
      dailyCarbsGoal: scale(applied.dailyCarbsGoal),
    };
    const diff = diffGoalMetrics(applied, metrics);
    if (diff.length === 0) return null;
    return { metrics, diff };
  }

  private detectGoalAchievement(args: {
    profileGoal: 'lose' | 'gain' | 'maintain';
    targetWeightKg: number | null;
    targetWeightMinKg: number | null;
    targetWeightMaxKg: number | null;
    weights: { date: string; weightKg: number }[];
    actualRateKgPerWeek: number | null;
    sufficient: boolean;
  }) {
    const {
      profileGoal,
      targetWeightKg,
      targetWeightMinKg,
      targetWeightMaxKg,
      weights,
      sufficient,
    } = args;
    if (!sufficient || weights.length < 3) {
      return {
        achieved: false,
        status: 'insufficient_data' as const,
        message:
          'Not enough data to determine goal achievement from the trend.',
        trendWeightKg: null,
      };
    }

    const trendWeightKg = this.trendWeightAtEnd(weights);
    if (trendWeightKg == null) {
      return {
        achieved: false,
        status: 'insufficient_data' as const,
        message:
          'Not enough data to determine goal achievement from the trend.',
        trendWeightKg: null,
      };
    }

    if (profileGoal === 'maintain') {
      const hasRange = targetWeightMinKg != null && targetWeightMaxKg != null;
      if (hasRange) {
        const inRange =
          trendWeightKg >= targetWeightMinKg! &&
          trendWeightKg <= targetWeightMaxKg!;
        const belowRange = trendWeightKg < targetWeightMinKg!;
        const aboveRange = trendWeightKg > targetWeightMaxKg!;
        const recent = weights.slice(-5);
        const recentInRangeCount = recent.filter(
          (w) =>
            w.weightKg >= targetWeightMinKg! &&
            w.weightKg <= targetWeightMaxKg!,
        ).length;
        const stable =
          recent.length >= 3
            ? recentInRangeCount >= Math.min(3, recent.length)
            : inRange;
        const achieved = inRange && stable;
        return {
          achieved,
          status: achieved
            ? ('maintaining' as const)
            : inRange
              ? ('stabilizing' as const)
              : ('not_achieved' as const),
          message: achieved
            ? 'Weight is stably holding within the target range based on trend.'
            : inRange
              ? 'Weight is within range based on trend, but stability is still being confirmed.'
              : belowRange
                ? 'Trend weight is below the target maintenance range.'
                : 'Trend weight is above the target maintenance range.',
          trendWeightKg,
          targetWeightKg,
          targetWeightMinKg,
          targetWeightMaxKg,
          inRange,
          belowRange,
          aboveRange,
          stableInRange: achieved,
          recentInRangeCount,
          recentCount: recent.length,
        };
      }

      if (targetWeightKg == null) {
        return {
          achieved: false,
          status: 'not_applicable' as const,
          message: 'Target weight/range for maintenance is not set.',
          trendWeightKg,
        };
      }
      const diff = Math.abs(trendWeightKg - targetWeightKg);
      const inRange = diff <= 1.0;
      return {
        achieved: inRange,
        status: inRange ? ('maintaining' as const) : ('not_achieved' as const),
        message: inRange
          ? 'Weight is staying within the target range based on trend.'
          : 'Trend weight is outside the maintenance range.',
        trendWeightKg,
        targetWeightKg,
        toleranceKg: 1.0,
        inRange,
      };
    }

    if (targetWeightKg == null) {
      return {
        achieved: false,
        status: 'not_applicable' as const,
        message: 'Target weight is not set.',
        trendWeightKg,
      };
    }

    const achieved =
      profileGoal === 'lose'
        ? trendWeightKg <= targetWeightKg
        : trendWeightKg >= targetWeightKg;

    return {
      achieved,
      status: achieved ? ('achieved' as const) : ('not_achieved' as const),
      message: achieved
        ? 'Goal reached based on trend. You can switch to maintenance, set a new goal, or adjust your pace.'
        : 'Goal not reached yet based on trend.',
      trendWeightKg,
      targetWeightKg,
      remainingKg: Math.round((targetWeightKg - trendWeightKg) * 10) / 10,
    };
  }

  private trendWeightAtEnd(
    points: { date: string; weightKg: number }[],
  ): number | null {
    if (points.length < 2) return null;
    const sorted = [...points].sort((a, b) => a.date.localeCompare(b.date));
    const startMs = Date.parse(`${sorted[0]!.date}T00:00:00Z`);
    const xs = sorted.map(
      (p) => (Date.parse(`${p.date}T00:00:00Z`) - startMs) / 86400000,
    );
    const ys = sorted.map((p) => p.weightKg);
    const n = xs.length;
    const meanX = xs.reduce((s, x) => s + x, 0) / n;
    const meanY = ys.reduce((s, y) => s + y, 0) / n;
    let num = 0;
    let den = 0;
    for (let i = 0; i < n; i++) {
      num += (xs[i]! - meanX) * (ys[i]! - meanY);
      den += (xs[i]! - meanX) ** 2;
    }
    if (den === 0) return sorted[sorted.length - 1]!.weightKg;
    const slope = num / den;
    const intercept = meanY - slope * meanX;
    const lastX = xs[xs.length - 1]!;
    return Math.round((intercept + slope * lastX) * 100) / 100;
  }
}
