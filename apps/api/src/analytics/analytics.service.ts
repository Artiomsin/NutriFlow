import { Inject, Injectable } from '@nestjs/common';
import type { Db } from '../db/db';
import { DB } from '../db/db.module';
import { dailySummary } from '../db/schema/dailySummary';
import { dailyActivity } from '../db/schema/dailyActivity';
import { userGoals } from '../db/schema/userGoals';
import { userSleep } from '../db/schema/userSleep';
import { userWorkouts } from '../db/schema/userWorkouts';
import { eq, and, gte, lte, gt, lt, isNull, or, desc } from 'drizzle-orm';
import {
  currentUserDate,
  formatDateInTimeZone,
  profileTimeZone,
  zonedDayRange,
} from '../common/time/user-date';
import { roundNutrition } from '../common/nutrition/precision';

@Injectable()
export class AnalyticsService {
  constructor(@Inject(DB) private readonly db: Db) {}

  async getAnalytics(userId: string, period: 'week' | 'month') {
    const [toDate, timeZone] = await Promise.all([
      currentUserDate(userId, this.db),
      profileTimeZone(userId, this.db),
    ]);
    const from = new Date(`${toDate}T12:00:00Z`);
    from.setUTCDate(from.getUTCDate() - (period === 'week' ? 6 : 29));
    const fromDate = this.toDateStr(from);
    return this.computeAnalytics(userId, fromDate, toDate, period, timeZone);
  }
  async getCustomRange(userId: string, from: string, to: string) {
    const timeZone = await profileTimeZone(userId, this.db);
    return this.computeAnalytics(userId, from, to, 'custom', timeZone);
  }
  private async computeAnalytics(
    userId: string,
    fromDate: string,
    toDate: string,
    period: string,
    timeZone: string,
  ) {
    // Never include future calendar days in the denominator: they are not
    // missed yet and would unfairly lower percentages.
    const todayInTz = formatDateInTimeZone(new Date(), timeZone);
    const effectiveToDate = toDate > todayInTz ? todayInTz : toDate;
    const fromMs = new Date(`${fromDate}T00:00:00Z`).getTime();
    const effectiveToMs = new Date(`${effectiveToDate}T00:00:00Z`).getTime();
    const totalDays = Math.max(
      0,
      Math.round((effectiveToMs - fromMs) / 86_400_000) + 1,
    );

    const days = await this.db
      .select()
      .from(dailySummary)
      .where(
        and(
          eq(dailySummary.userId, userId),
          gte(dailySummary.date, fromDate),
          lte(dailySummary.date, effectiveToDate),
        ),
      )
      .orderBy(dailySummary.date);
    // Aggregate the period against the goal that was in effect at its end, so
    // past weeks/months do not get compared with a goal changed later.
    const goals = await this.findGoalsAt(userId, effectiveToDate, timeZone);
    const daysTracked = days.length;

    const activityRows = await this.db
      .select()
      .from(dailyActivity)
      .where(
        and(
          eq(dailyActivity.userId, userId),
          gte(dailyActivity.date, fromDate),
          lte(dailyActivity.date, effectiveToDate),
        ),
      );

    const [sleepRows, workoutRows] = await Promise.all([
      this.db
        .select()
        .from(userSleep)
        .where(
          and(
            eq(userSleep.userId, userId),
            gte(userSleep.localDate, fromDate),
            lte(userSleep.localDate, effectiveToDate),
          ),
        ),
      this.db
        .select()
        .from(userWorkouts)
        .where(
          and(
            eq(userWorkouts.userId, userId),
            gte(userWorkouts.localDate, fromDate),
            lte(userWorkouts.localDate, effectiveToDate),
          ),
        ),
    ]);

    // Variant A: missed days count as 0, so denominator is the whole period.
    const denom = Math.max(totalDays, 1);
    const hasPeriod = totalDays > 0;

    const sumCalories = days.reduce((s, d) => s + (d.totalCalories ?? 0), 0);
    const sumProtein = days.reduce((s, d) => s + (d.totalProtein ?? 0), 0);
    const sumFat = days.reduce((s, d) => s + (d.totalFat ?? 0), 0);
    const sumCarbs = days.reduce((s, d) => s + (d.totalCarbs ?? 0), 0);
    const sumWater = days.reduce((s, d) => s + (d.totalWaterMl ?? 0), 0);

    const foodDaysTracked = days.filter(
      (d) =>
        (d.totalCalories ?? 0) > 0 ||
        (d.totalProtein ?? 0) > 0 ||
        (d.totalFat ?? 0) > 0 ||
        (d.totalCarbs ?? 0) > 0,
    ).length;
    const waterDaysTracked = days.filter(
      (d) => (d.totalWaterMl ?? 0) > 0,
    ).length;

    const avgCalories = hasPeriod ? roundNutrition(sumCalories / denom) : 0;
    const avgProtein = hasPeriod ? roundNutrition(sumProtein / denom) : 0;
    const avgWater = hasPeriod ? Math.round(sumWater / denom) : 0;
    const avgFat = hasPeriod ? roundNutrition(sumFat / denom) : 0;
    const avgCarbs = hasPeriod ? roundNutrition(sumCarbs / denom) : 0;
    const goalCalories = goals?.dailyCaloriesGoal ?? null;
    const goalProtein = goals?.dailyProteinGoal ?? null;
    const goalFat = goals?.dailyFatGoal ?? null;
    const goalCarbs = goals?.dailyCarbsGoal ?? null;
    const goalWater = goals?.dailyWaterGoal ?? null;
    const goalCaloriesPct =
      goalCalories && goalCalories > 0 && hasPeriod
        ? Math.round((sumCalories / (goalCalories * denom)) * 100)
        : null;
    const goalProteinPct =
      goalProtein && goalProtein > 0 && hasPeriod
        ? Math.round((sumProtein / (goalProtein * denom)) * 100)
        : null;
    const goalFatPct =
      goalFat && goalFat > 0 && hasPeriod
        ? Math.round((sumFat / (goalFat * denom)) * 100)
        : null;
    const goalCarbsPct =
      goalCarbs && goalCarbs > 0 && hasPeriod
        ? Math.round((sumCarbs / (goalCarbs * denom)) * 100)
        : null;
    const goalWaterPct =
      goalWater && goalWater > 0 && hasPeriod
        ? Math.round((sumWater / (goalWater * denom)) * 100)
        : null;

    const sumSteps = activityRows.reduce((s, d) => s + (d.steps ?? 0), 0);
    const sumActiveCalories = activityRows.reduce(
      (s, d) => s + (d.activeCalories ?? 0),
      0,
    );
    const activityDaysTracked = activityRows.filter(
      (d) => (d.steps ?? 0) > 0 || (d.activeCalories ?? 0) > 0,
    ).length;
    const avgSteps = hasPeriod ? Math.round(sumSteps / denom) : 0;
    const avgActiveCalories = hasPeriod
      ? Math.round(sumActiveCalories / denom)
      : 0;
    const goalSteps = goals?.dailyStepsGoal ?? null;
    const goalActiveCalories = goals?.dailyActiveCaloriesGoal ?? null;
    const goalStepsPct =
      goalSteps && goalSteps > 0 && hasPeriod
        ? Math.round((sumSteps / (goalSteps * denom)) * 100)
        : null;
    const goalActiveCaloriesPct =
      goalActiveCalories && goalActiveCalories > 0 && hasPeriod
        ? Math.round((sumActiveCalories / (goalActiveCalories * denom)) * 100)
        : null;

    const sleepMinMinutes = goals?.nightlySleepMinMinutes ?? null;
    const sleepMaxMinutes = goals?.nightlySleepMaxMinutes ?? null;
    const sleepNights = sleepRows.filter((n) => n.asleepSeconds != null);
    const sleepNightsTracked = sleepNights.length;
    // Denominator is the period length (variant A): missed nights count as 0.
    const sleepTotalNights = totalDays;
    const sleepNightsInRange =
      sleepNights.length > 0 && sleepMinMinutes && sleepMaxMinutes
        ? sleepNights.filter((n) => {
            const minutes = Number(n.asleepSeconds) / 60;
            return minutes >= sleepMinMinutes && minutes <= sleepMaxMinutes;
          }).length
        : 0;

    const workoutsDone = workoutRows.length;
    const workoutMinutes = Math.round(
      workoutRows.reduce((s, w) => s + Number(w.durationSeconds) / 60, 0),
    );
    const streak = this.calculateStreak(days, effectiveToDate);
    const trend = this.calculateTrend(days);
    const daily = days.map((d) => {
      const cals = d.totalCalories ?? 0;
      const prot = d.totalProtein ?? 0;
      const ft = d.totalFat ?? 0;
      const crb = d.totalCarbs ?? 0;
      const wat = d.totalWaterMl ?? 0;
      return {
        date: d.date,
        calories: cals,
        protein: prot,
        fat: ft,
        carbs: crb,
        water: wat,
        caloriesPct:
          goalCalories && goalCalories > 0
            ? Math.round((cals / goalCalories) * 100)
            : null,
        proteinPct:
          goalProtein && goalProtein > 0
            ? Math.round((prot / goalProtein) * 100)
            : null,
        fatPct:
          goalFat && goalFat > 0 ? Math.round((ft / goalFat) * 100) : null,
        carbsPct:
          goalCarbs && goalCarbs > 0
            ? Math.round((crb / goalCarbs) * 100)
            : null,
        waterPct:
          goalWater && goalWater > 0
            ? Math.round((wat / goalWater) * 100)
            : null,
      };
    });
    return {
      period,
      fromDate,
      toDate: effectiveToDate,
      averageCalories: avgCalories,
      averageProtein: avgProtein,
      averageFat: avgFat,
      averageCarbs: avgCarbs,
      averageWater: avgWater,
      goalCalories,
      goalCaloriesPct,
      goalProtein,
      goalProteinPct,
      goalFat,
      goalFatPct,
      goalCarbs,
      goalCarbsPct,
      goalWater,
      goalWaterPct,
      daysTracked,
      totalDays,
      foodDaysTracked,
      waterDaysTracked,
      activityDaysTracked,
      streak: streak.count,
      streakStart: streak.start,
      trend,
      daily,
      avgSteps,
      avgActiveCalories,
      goalSteps,
      goalStepsPct,
      goalActiveCalories,
      goalActiveCaloriesPct,
      sleepTotalNights,
      sleepNightsTracked,
      sleepNightsInRange,
      workoutsDone,
      workoutMinutes,
    };
  }
  private async findGoalsAt(
    userId: string,
    date: string,
    timeZone: string,
  ): Promise<typeof userGoals.$inferSelect | undefined> {
    const { start, end } = zonedDayRange(date, timeZone);
    const [goals] = await this.db
      .select()
      .from(userGoals)
      .where(
        and(
          eq(userGoals.userId, userId),
          lt(userGoals.startedAt, end),
          or(isNull(userGoals.endedAt), gt(userGoals.endedAt, start))!,
        ),
      )
      .orderBy(desc(userGoals.startedAt))
      .limit(1);

    if (goals) return goals;

    // Periods before the first goal version fall back to the active goal.
    const [active] = await this.db
      .select()
      .from(userGoals)
      .where(and(eq(userGoals.userId, userId), isNull(userGoals.endedAt)))
      .orderBy(desc(userGoals.startedAt))
      .limit(1);
    return active;
  }

  private calculateStreak(
    days: { date: string; totalCalories: number | null }[],
    anchorDate: string,
  ) {
    if (days.length === 0) {
      return { count: 0, start: null };
    }
    let count = 0;
    let start = '';
    const today = new Date(`${anchorDate}T12:00:00Z`);
    const dateSet = new Set(days.map((d) => d.date));
    for (let i = 0; i < 365; i++) {
      const check = new Date(today);
      check.setUTCDate(check.getUTCDate() - i);
      const checkStr = this.toDateStr(check);
      if (dateSet.has(checkStr)) {
        count++;
        start = check.toISOString();
      } else {
        break;
      }
    }
    return { count, start: count > 0 ? start : null };
  }
  private calculateTrend(days: { totalCalories: number | null }[]): string {
    if (days.length < 4) {
      return 'insufficient_data';
    }
    const mid = Math.floor(days.length / 2);
    const firstHalf = days.slice(0, mid);
    const secondHalf = days.slice(mid);
    const avgFirst =
      firstHalf.reduce((s, d) => s + (d.totalCalories ?? 0), 0) /
      firstHalf.length;
    const avgSecond =
      secondHalf.reduce((s, d) => s + (d.totalCalories ?? 0), 0) /
      secondHalf.length;
    if (avgFirst === 0) return 'insufficient_data';
    const diff = ((avgSecond - avgFirst) / avgFirst) * 100;
    if (diff > 5) return 'increasing';
    if (diff < -5) return 'decreasing';
    return 'stable';
  }

  private toDateStr(date: Date): string {
    return date.toISOString().slice(0, 10);
  }
}
