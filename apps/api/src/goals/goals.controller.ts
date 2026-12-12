import {
  Controller,
  Get,
  Post,
  Patch,
  Body,
  Query,
  UseGuards,
  Param,
  ParseUUIDPipe,
  Headers,
  BadRequestException,
} from '@nestjs/common';
import { GoalsService } from './goals.service';
import {
  updateGoalsSchema,
  goalsQuerySchema,
  goalsHistoryQuerySchema,
  progressQuerySchema,
  progressApplySchema,
  progressSnoozeSchema,
  clearManualOverrideSchema,
  newCycleSchema,
  previewDraftSchema,
} from './goals.schema';
import type {
  UpdateGoalsDto,
  GoalsQueryDto,
  GoalsHistoryQueryDto,
  ProgressQueryDto,
  ProgressApplyDto,
  ProgressSnoozeDto,
  ClearManualOverrideDto,
  NewCycleDto,
  GoalsPreviewDraftDto,
} from './goals.schema';
import { ZodValidationPipe } from '../common/validation/zod-validation.pipe';
import { JwtAuthGuard } from '../auth/jwt.guard';
import { User } from '../auth/decorators/user.decorator';
import type { AuthPayload } from '../auth/types/auth.types';
import { GoalPersonalizationService } from './personalization/goal-personalization.service';
import { GoalsProgressService } from './goals-progress.service';
import {
  localizeProgressText,
  parseProgressLocale,
} from './goals-progress.localization';

@Controller('goals')
@UseGuards(JwtAuthGuard)
export class GoalsController {
  constructor(
    private readonly goalsService: GoalsService,
    private readonly personalizationService: GoalPersonalizationService,
    private readonly progressService: GoalsProgressService,
  ) {}

  @Get()
  findMe(
    @User() user: AuthPayload,
    @Query(new ZodValidationPipe(goalsQuerySchema))
    query: GoalsQueryDto,
  ) {
    return query.date
      ? this.goalsService.findByUserId(user.userId, query.date)
      : this.goalsService.findByUserId(user.userId);
  }

  @Get('preview')
  preview(@User() user: AuthPayload) {
    return this.goalsService.preview(user.userId);
  }

  @Post('preview/draft')
  previewDraft(
    @Body(new ZodValidationPipe(previewDraftSchema)) data: GoalsPreviewDraftDto,
  ) {
    return this.goalsService.previewDraft(data);
  }

  @Patch()
  update(
    @User() user: AuthPayload,
    @Body(new ZodValidationPipe(updateGoalsSchema)) data: UpdateGoalsDto,
  ) {
    return this.goalsService.update(user.userId, data);
  }

  @Post('calculate')
  calculate(@User() user: AuthPayload) {
    return this.goalsService.calculate(user.userId, undefined, {
      reason: 'recalculate_requested',
      trigger: 'recalculate_requested',
    });
  }

  @Post('reset-to-automatic')
  resetToAutomatic(@User() user: AuthPayload) {
    return this.goalsService.resetToAutomatic(user.userId);
  }

  @Post('manual-mode')
  setManualMode(@User() user: AuthPayload) {
    return this.goalsService.setManualMode(user.userId);
  }

  @Post('clear-manual-overrides')
  clearManualOverrides(@User() user: AuthPayload) {
    return this.goalsService.clearManualOverrides(user.userId);
  }

  @Post('clear-manual-override')
  clearManualOverride(
    @User() user: AuthPayload,
    @Body(new ZodValidationPipe(clearManualOverrideSchema))
    body: ClearManualOverrideDto,
  ) {
    return this.goalsService.clearManualOverride(user.userId, body.metric);
  }

  @Post('new-cycle')
  startNewCycle(
    @User() user: AuthPayload,
    @Body(new ZodValidationPipe(newCycleSchema)) body: NewCycleDto,
  ) {
    return this.goalsService.startNewCycle(user.userId, body);
  }

  @Post('personalize')
  personalize(@User() user: AuthPayload) {
    return this.personalizationService.personalize(user.userId);
  }

  @Get('personalization')
  personalizationState(@User() user: AuthPayload) {
    return this.personalizationService.getPersonalizationState(user.userId);
  }

  @Post('personalization/:id/accept')
  acceptRecommendation(
    @User() user: AuthPayload,
    @Param('id', new ParseUUIDPipe()) id: string,
  ) {
    return this.personalizationService.acceptRecommendation(user.userId, id);
  }

  @Post('personalization/:id/dismiss')
  dismissRecommendation(
    @User() user: AuthPayload,
    @Param('id', new ParseUUIDPipe()) id: string,
  ) {
    return this.personalizationService.dismissRecommendation(user.userId, id);
  }

  @Get('progress')
  async progress(
    @User() user: AuthPayload,
    @Query(new ZodValidationPipe(progressQuerySchema))
    query: ProgressQueryDto,
    @Headers('accept-language') acceptLanguage?: string,
  ) {
    const result = await this.progressService.getWeeklyProgress(
      user.userId,
      query.days,
      parseProgressLocale(acceptLanguage),
    );
    if (!result?.recommendation) return result;
    const recommendation = { ...(result.recommendation as any) };
    delete recommendation.suggestedAdjustment;
    return { ...result, recommendation };
  }

  @Post('progress/snooze')
  async snoozeProgressAdjustment(
    @User() user: AuthPayload,
    @Body(new ZodValidationPipe(progressSnoozeSchema))
    body?: ProgressSnoozeDto,
  ) {
    const days = body?.days ?? 7;
    return this.progressService.snoozeMicroAdjustment(user.userId, days);
  }

  @Post('progress/apply')
  async applyProgressAdjustment(
    @User() user: AuthPayload,
    @Query(new ZodValidationPipe(progressQuerySchema))
    query: ProgressQueryDto,
    @Body(new ZodValidationPipe(progressApplySchema))
    body?: ProgressApplyDto,
    @Headers('accept-language') acceptLanguage?: string,
  ) {
    const locale = parseProgressLocale(acceptLanguage);
    const days = body?.days ?? query.days ?? 14;
    const progress = await this.progressService.getWeeklyProgress(
      user.userId,
      days,
      locale,
    );
    const recommendation = progress.recommendation;
    const adjustment = progress.microAdjustment;
    if (progress.personalizationPending) {
      throw new BadRequestException({
        message: localizeProgressText(
          'A plan review is pending. Review it in Goals before applying a quick adjustment.',
          locale,
        ),
        personalizationPending: true,
      });
    }
    if (!adjustment || adjustment.diff.length === 0) {
      throw new BadRequestException(
        localizeProgressText('No quick adjustment to apply', locale),
      );
    }
    if (recommendation.canApply !== true) {
      throw new BadRequestException({
        message: localizeProgressText(
          'Quick adjustment is not available yet. Keep following the current plan.',
          locale,
        ),
        nextAvailableAt: recommendation.nextAvailableAt ?? null,
      });
    }

    // If client passed explicit metrics (confirmable apply), verify they match
    // the currently computed adjustment to avoid applying stale/conflicting data.
    if (body?.metrics) {
      const expected = adjustment.metrics;
      const keys = Object.keys(expected) as (keyof typeof expected)[];
      const mismatches = keys.filter(
        (k) => (body.metrics?.[k] ?? null) !== (expected[k] ?? null),
      );
      if (mismatches.length > 0) {
        throw new BadRequestException({
          message: localizeProgressText(
            'Provided metrics do not match current progress adjustment. Refresh progress and retry.',
            locale,
          ),
          mismatches,
        });
      }
    }

    // A quick adjustment only changes nutrition targets. Pace and target date
    // are plan-level and are handled by the personalization flow, so its
    // audit trail and cooldown stay the single source of truth.
    const updated = await this.goalsService.applyGoalMetrics(
      user.userId,
      adjustment.metrics,
      {
        reason: `micro_${
          recommendation.action && recommendation.action !== 'none'
            ? recommendation.action
            : 'adjustment'
        }`,
        appliedBasis: {
          fromProgress: true,
          microAdjustment: true,
          period: progress.period,
          status: progress.status,
          reason: progress.reason,
          action: recommendation.action,
          confirmedMetrics: body?.metrics ? true : false,
        },
      },
    );
    await this.progressService.clearMicroSnooze(user.userId);
    await this.progressService.logMicroApplied(user.userId, {
      periodDays: progress.period?.days ?? null,
      status: progress.status ?? null,
      currentCaloriesGoal:
        (progress.appliedGoals as any)?.dailyCaloriesGoal ?? null,
      proposedCaloriesGoal: adjustment.metrics.dailyCaloriesGoal ?? null,
      deltaKcal:
        adjustment.metrics.dailyCaloriesGoal != null &&
        (progress.appliedGoals as any)?.dailyCaloriesGoal != null
          ? Number(adjustment.metrics.dailyCaloriesGoal) -
            Number((progress.appliedGoals as any).dailyCaloriesGoal)
          : null,
    });
    return updated;
  }

  @Get('history')
  goalHistory(
    @User() user: AuthPayload,
    @Query(new ZodValidationPipe(goalsHistoryQuerySchema))
    query: GoalsHistoryQueryDto,
  ) {
    return this.goalsService.getHistory(user.userId, query);
  }
}
