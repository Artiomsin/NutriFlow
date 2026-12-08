import Foundation

struct UserGoals: Codable, Sendable, Equatable {
    let id: String?
    let userId: String?
    let dailyCaloriesGoal: Double?
    let dailyProteinGoal: Double?
    let dailyFatGoal: Double?
    let dailyCarbsGoal: Double?
    let dailyWaterGoal: Int?
    
    let dailyStepsGoal: Int?
    let dailyActiveCaloriesGoal: Int?
    
    let weeklyWorkoutsGoal: Int?
    let weeklyWorkoutMinutesGoal: Int?
    
    let nightlySleepMinMinutes: Int?
    let nightlySleepMaxMinutes: Int?
    
    let source: String?
    let createdAt: String?
    let updatedAt: String?

    var mode: GoalMode? = nil
    var manualOverrides: [GoalMetricKey: ManualGoalOverride]? = nil
    var fixedMetrics: [GoalMetricKey]? = nil
    var suggestion: GoalSuggestion? = nil
    var hasPendingSuggestion: Bool? = nil

    private enum CodingKeys: String, CodingKey {
        case id, userId
        case dailyCaloriesGoal, dailyProteinGoal, dailyFatGoal, dailyCarbsGoal, dailyWaterGoal
        case dailyStepsGoal, dailyActiveCaloriesGoal
        case weeklyWorkoutsGoal, weeklyWorkoutMinutesGoal
        case nightlySleepMinMinutes, nightlySleepMaxMinutes
        case source, createdAt, updatedAt
        case mode, manualOverrides, fixedMetrics, suggestion, hasPendingSuggestion
    }

    init(
        id: String?,
        userId: String?,
        dailyCaloriesGoal: Double?,
        dailyProteinGoal: Double?,
        dailyFatGoal: Double?,
        dailyCarbsGoal: Double?,
        dailyWaterGoal: Int?,
        dailyStepsGoal: Int?,
        dailyActiveCaloriesGoal: Int?,
        weeklyWorkoutsGoal: Int?,
        weeklyWorkoutMinutesGoal: Int?,
        nightlySleepMinMinutes: Int?,
        nightlySleepMaxMinutes: Int?,
        source: String?,
        createdAt: String?,
        updatedAt: String?
    ) {
        self.id = id
        self.userId = userId
        self.dailyCaloriesGoal = dailyCaloriesGoal
        self.dailyProteinGoal = dailyProteinGoal
        self.dailyFatGoal = dailyFatGoal
        self.dailyCarbsGoal = dailyCarbsGoal
        self.dailyWaterGoal = dailyWaterGoal
        self.dailyStepsGoal = dailyStepsGoal
        self.dailyActiveCaloriesGoal = dailyActiveCaloriesGoal
        self.weeklyWorkoutsGoal = weeklyWorkoutsGoal
        self.weeklyWorkoutMinutesGoal = weeklyWorkoutMinutesGoal
        self.nightlySleepMinMinutes = nightlySleepMinMinutes
        self.nightlySleepMaxMinutes = nightlySleepMaxMinutes
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        userId = try container.decodeIfPresent(String.self, forKey: .userId)
        dailyCaloriesGoal = try container.decodeIfPresent(Double.self, forKey: .dailyCaloriesGoal)
        dailyProteinGoal = try container.decodeIfPresent(Double.self, forKey: .dailyProteinGoal)
        dailyFatGoal = try container.decodeIfPresent(Double.self, forKey: .dailyFatGoal)
        dailyCarbsGoal = try container.decodeIfPresent(Double.self, forKey: .dailyCarbsGoal)
        dailyWaterGoal = try container.decodeIfPresent(Int.self, forKey: .dailyWaterGoal)
        dailyStepsGoal = try container.decodeIfPresent(Int.self, forKey: .dailyStepsGoal)
        dailyActiveCaloriesGoal = try container.decodeIfPresent(Int.self, forKey: .dailyActiveCaloriesGoal)
        weeklyWorkoutsGoal = try container.decodeIfPresent(Int.self, forKey: .weeklyWorkoutsGoal)
        weeklyWorkoutMinutesGoal = try container.decodeIfPresent(Int.self, forKey: .weeklyWorkoutMinutesGoal)
        nightlySleepMinMinutes = try container.decodeIfPresent(Int.self, forKey: .nightlySleepMinMinutes)
        nightlySleepMaxMinutes = try container.decodeIfPresent(Int.self, forKey: .nightlySleepMaxMinutes)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        mode = try container.decodeIfPresent(GoalMode.self, forKey: .mode)
        manualOverrides = try decodeManualOverrides(from: container, forKey: .manualOverrides)
        fixedMetrics = try container.decodeIfPresent([GoalMetricKey].self, forKey: .fixedMetrics)
        suggestion = try container.decodeIfPresent(GoalSuggestion.self, forKey: .suggestion)
        hasPendingSuggestion = try container.decodeIfPresent(Bool.self, forKey: .hasPendingSuggestion)
    }
}

enum GoalMode: String, Codable, Sendable, Equatable {
    case auto
    case manual
}

enum GoalMetricKey: String, Codable, CodingKey, CaseIterable, Sendable, Hashable {
    case dailyCaloriesGoal
    case dailyProteinGoal
    case dailyFatGoal
    case dailyCarbsGoal
    case dailyWaterGoal
    case dailyStepsGoal
    case dailyActiveCaloriesGoal
    case weeklyWorkoutsGoal
    case weeklyWorkoutMinutesGoal
    case nightlySleepMinMinutes
    case nightlySleepMaxMinutes
}

struct ManualGoalOverride: Codable, Sendable, Equatable {
    let value: Double
    let setAt: String
}

struct GoalSuggestion: Codable, Sendable, Equatable {
    let goals: GoalMetrics
    let reason: String?
    let suggestedAt: String?
    let diff: [GoalMetricChange]
    let clearedFields: [GoalMetricKey]

    private struct BasisPayload: Codable {
        let clearedFields: [GoalMetricKey]?
    }

    private enum CodingKeys: String, CodingKey {
        case goals, reason, suggestedAt, diff, basis, clearedFields
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        goals = try container.decode(GoalMetrics.self, forKey: .goals)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        suggestedAt = try container.decodeIfPresent(String.self, forKey: .suggestedAt)
        diff = try container.decodeIfPresent([GoalMetricChange].self, forKey: .diff) ?? []
        let basis = try container.decodeIfPresent(BasisPayload.self, forKey: .basis)
        clearedFields = try basis?.clearedFields
            ?? container.decodeIfPresent([GoalMetricKey].self, forKey: .clearedFields)
            ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(goals, forKey: .goals)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encodeIfPresent(suggestedAt, forKey: .suggestedAt)
        try container.encode(diff, forKey: .diff)
        try container.encode(clearedFields, forKey: .clearedFields)
    }
}

struct UpdateGoalsRequest: Codable, Sendable {
    let dailyCaloriesGoal: Double?
    let dailyProteinGoal: Double?
    let dailyFatGoal: Double?
    let dailyCarbsGoal: Double?
    let dailyWaterGoal: Int?
    let dailyStepsGoal: Int?
    let dailyActiveCaloriesGoal: Int?
    let weeklyWorkoutsGoal: Int?
    let weeklyWorkoutMinutesGoal: Int?
    let nightlySleepMinMinutes: Int?
    let nightlySleepMaxMinutes: Int?

    private enum CodingKeys: String, CodingKey {
        case dailyCaloriesGoal, dailyProteinGoal, dailyFatGoal, dailyCarbsGoal
        case dailyWaterGoal, dailyStepsGoal, dailyActiveCaloriesGoal
        case weeklyWorkoutsGoal, weeklyWorkoutMinutesGoal
        case nightlySleepMinMinutes, nightlySleepMaxMinutes
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(dailyCaloriesGoal, forKey: .dailyCaloriesGoal)
        try container.encodeIfPresent(dailyProteinGoal, forKey: .dailyProteinGoal)
        try container.encodeIfPresent(dailyFatGoal, forKey: .dailyFatGoal)
        try container.encodeIfPresent(dailyCarbsGoal, forKey: .dailyCarbsGoal)
        try container.encodeIfPresent(dailyWaterGoal, forKey: .dailyWaterGoal)
        try container.encodeIfPresent(dailyStepsGoal, forKey: .dailyStepsGoal)
        try container.encodeIfPresent(dailyActiveCaloriesGoal, forKey: .dailyActiveCaloriesGoal)
        try container.encodeIfPresent(weeklyWorkoutsGoal, forKey: .weeklyWorkoutsGoal)
        try container.encodeIfPresent(weeklyWorkoutMinutesGoal, forKey: .weeklyWorkoutMinutesGoal)
        try container.encodeIfPresent(nightlySleepMinMinutes, forKey: .nightlySleepMinMinutes)
        try container.encodeIfPresent(nightlySleepMaxMinutes, forKey: .nightlySleepMaxMinutes)
    }
}

struct GoalMetrics: Codable, Sendable, Equatable {
    let dailyCaloriesGoal: Double?
    let dailyProteinGoal: Double?
    let dailyFatGoal: Double?
    let dailyCarbsGoal: Double?
    let dailyWaterGoal: Int?

    let dailyStepsGoal: Int?
    let dailyActiveCaloriesGoal: Int?

    let weeklyWorkoutsGoal: Int?
    let weeklyWorkoutMinutesGoal: Int?

    let nightlySleepMinMinutes: Int?
    let nightlySleepMaxMinutes: Int?
}

struct RecommendationConfidence: Codable, Sendable {
    let level: String
    let dataQualityScore: Double
    let trackedDays: Int
    let weightLogsCount: Int
    let activityDays: Int
    let workoutCount: Int
    let sleepNights: Int
    let adherenceStepsPct: Double?
    let weightTrendKgPerWeek: Double?
}

struct SuggestedGoalPlan: Codable, Sendable, Equatable {
    let weeklyRateKg: Double?
    let targetDate: String?
    let previousWeeklyRateKg: Double?
    let previousTargetDate: String?
}

struct GoalRecommendation: Codable, Sendable {
    let id: String
    let userId: String?
    let status: String
    let previousGoals: GoalMetrics
    let recommendedGoals: GoalMetrics
    let analysisPeriodStart: String
    let analysisPeriodEnd: String
    let reasons: [String]
    let confidence: RecommendationConfidence
    let createdAt: String
    let expiresAt: String
    let acceptedAt: String?
    let dismissedAt: String?
    let suggestedPlan: SuggestedGoalPlan?
}

struct PersonalizationState: Codable, Sendable {
    let pending: GoalRecommendation?
    let personalizationDue: Bool
    let nextAvailableAt: String?
}

struct DismissResult: Codable, Sendable {
    let dismissed: Bool
}

/// One goal field that changed when a new goal version was created.
struct GoalMetricChange: Codable, Sendable, Identifiable, Equatable {
    let metric: String
    let from: Double?
    let to: Double?

    var id: String { metric }
}

enum GoalHistoryValue: Codable, Sendable, Equatable {
    case number(Double)
    case text(String)
    case none

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .none
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .text(value)
        } else {
            self = .none
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .none: try container.encodeNil()
        }
    }
}

struct GoalPlanChange: Codable, Sendable, Identifiable, Equatable {
    let metric: String
    let from: GoalHistoryValue
    let to: GoalHistoryValue

    var id: String { metric }
}

/// A stored goal version. One entry is one change event, not one field.
struct GoalVersionEntry: Codable, Sendable, Identifiable {
    let id: String
    let startedAt: String
    let endedAt: String?
    let source: String
    let reason: String?
    let changes: [GoalMetricChange]
    let planChanges: [GoalPlanChange]
    let goal: GoalMetrics

    private enum CodingKeys: String, CodingKey {
        case id, startedAt, endedAt, source, reason
        case changes, planChanges, goal
    }

    init(
        id: String,
        startedAt: String,
        endedAt: String?,
        source: String,
        reason: String?,
        changes: [GoalMetricChange],
        planChanges: [GoalPlanChange] = [],
        goal: GoalMetrics
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.source = source
        self.reason = reason
        self.changes = changes
        self.planChanges = planChanges
        self.goal = goal
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        startedAt = try container.decode(String.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(String.self, forKey: .endedAt)
        source = try container.decode(String.self, forKey: .source)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        changes = try container.decodeIfPresent([GoalMetricChange].self, forKey: .changes) ?? []
        planChanges = try container.decodeIfPresent([GoalPlanChange].self, forKey: .planChanges) ?? []
        goal = try container.decode(GoalMetrics.self, forKey: .goal)
    }
}

struct GoalHistoryPage: Codable, Sendable {
    let items: [GoalVersionEntry]
    let nextCursor: String?
}

struct ApplySuggestionRequest: Encodable, Sendable {
    let metrics: [GoalMetricKey]?

    private enum CodingKeys: String, CodingKey {
        case metrics
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(metrics, forKey: .metrics)
    }
}

struct ClearManualOverrideRequest: Encodable, Sendable {
    let metric: GoalMetricKey
}

enum NewGoalCycleAction: String, Codable, Sendable {
    case maintain
    case setNewGoal = "set_new_goal"
    case adjustTempo = "adjust_tempo"
}

struct NewGoalCycleRequest: Encodable, Sendable {
    let action: NewGoalCycleAction
    let goal: Goal?
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let goalStartedAt: String?
}

/// Payload for the stateless onboarding preview. Nothing is persisted until
/// the person confirms the plan with `createProfile`.
struct GoalsPreviewDraftRequest: Encodable, Sendable {
    let weight: Double
    let height: Int
    let age: Int
    let gender: Gender
    let goal: Goal
    let activityLevel: ActivityLevel
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let timeZone: String?
}

struct GoalCalculationBasis: Codable, Sendable {
    let currentWeightKg: Double?
    let targetWeightKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let goal: Goal?
    let activityLevel: ActivityLevel?
}

struct GoalCalculationDetails: Codable, Sendable {
    let bmr: Double?
    let tdee: Double?
    let dailyCalories: Double?
    let rawDailyCalories: Double?
    let dailyDeltaKcal: Double?
    let targetRateKgPerWeek: Double?
    let paceSource: String?
    let minSafeCalories: Double?
    let maxSafeCalories: Double?
    let warnings: [String]?
    let limitedBySafety: Bool?
}

struct GoalEstimatedCompletion: Codable, Sendable {
    let plannedDate: String?
    let byTrendDate: String?
    let remainingKg: Double?
    let targetRateKgPerWeek: Double?
    let actualRateKgPerWeek: Double?
    let isApproximate: Bool?
}

struct GoalsPreview: Codable, Sendable {
    let mode: GoalMode?
    let recommended: GoalMetrics?
    let suggested: GoalMetrics?
    let applied: GoalMetrics?
    let fixedMetrics: [GoalMetricKey]?
    let manualOverrides: [GoalMetricKey: ManualGoalOverride]?
    let diff: [GoalMetricChange]?
    let autoDiff: [GoalMetricChange]?
    let basis: GoalCalculationBasis?
    let calories: GoalCalculationDetails?
    let willApplyAutomatically: Bool?
    let estimatedCompletion: GoalEstimatedCompletion?

    private enum CodingKeys: String, CodingKey {
        case mode, recommended, suggested, applied, fixedMetrics, manualOverrides
        case diff, autoDiff, basis, calories, willApplyAutomatically, estimatedCompletion
    }

    init(
        mode: GoalMode?,
        recommended: GoalMetrics?,
        suggested: GoalMetrics?,
        applied: GoalMetrics?,
        fixedMetrics: [GoalMetricKey]?,
        manualOverrides: [GoalMetricKey: ManualGoalOverride]?,
        diff: [GoalMetricChange]?,
        autoDiff: [GoalMetricChange]?,
        basis: GoalCalculationBasis?,
        calories: GoalCalculationDetails?,
        willApplyAutomatically: Bool?,
        estimatedCompletion: GoalEstimatedCompletion?
    ) {
        self.mode = mode
        self.recommended = recommended
        self.suggested = suggested
        self.applied = applied
        self.fixedMetrics = fixedMetrics
        self.manualOverrides = manualOverrides
        self.diff = diff
        self.autoDiff = autoDiff
        self.basis = basis
        self.calories = calories
        self.willApplyAutomatically = willApplyAutomatically
        self.estimatedCompletion = estimatedCompletion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(GoalMode.self, forKey: .mode)
        recommended = try container.decodeIfPresent(GoalMetrics.self, forKey: .recommended)
        suggested = try container.decodeIfPresent(GoalMetrics.self, forKey: .suggested)
        applied = try container.decodeIfPresent(GoalMetrics.self, forKey: .applied)
        fixedMetrics = try container.decodeIfPresent([GoalMetricKey].self, forKey: .fixedMetrics)
        manualOverrides = try decodeManualOverrides(from: container, forKey: .manualOverrides)
        diff = try container.decodeIfPresent([GoalMetricChange].self, forKey: .diff)
        autoDiff = try container.decodeIfPresent([GoalMetricChange].self, forKey: .autoDiff)
        basis = try container.decodeIfPresent(GoalCalculationBasis.self, forKey: .basis)
        calories = try container.decodeIfPresent(GoalCalculationDetails.self, forKey: .calories)
        willApplyAutomatically = try container.decodeIfPresent(Bool.self, forKey: .willApplyAutomatically)
        estimatedCompletion = try container.decodeIfPresent(GoalEstimatedCompletion.self, forKey: .estimatedCompletion)
    }
}

private func decodeManualOverrides<Key: CodingKey>(
    from container: KeyedDecodingContainer<Key>,
    forKey key: Key
) throws -> [GoalMetricKey: ManualGoalOverride]? {
    guard let rawOverrides = try container.decodeIfPresent(
        [String: ManualGoalOverride].self,
        forKey: key
    ) else {
        return nil
    }

    return rawOverrides.reduce(into: [:]) { overrides, entry in
        guard let metric = GoalMetricKey(rawValue: entry.key) else { return }
        overrides[metric] = entry.value
    }
}

struct ProgressPeriod: Codable, Sendable {
    let start: String?
    let end: String?
    let days: Int?
    let timeZone: String?
}

struct GoalsProgressMetrics: Codable, Sendable {
    let actualRateKgPerWeek: Double?
    let targetRateKgPerWeek: Double?
    let targetRateSource: String?
    let rateDeltaKgPerWeek: Double?
    let weighInsCount: Int?
    let loggedDaysCount: Int?
    let activityDaysCount: Int?
    let workoutDaysCount: Int?
    let sleepNightsCount: Int?
    let calorieAdherence: Double?
    let proteinAdherence: Double?
    var fatAdherence: Double? = nil
    var carbsAdherence: Double? = nil
    let avgCalories: Double?
    let avgProtein: Double?
    var avgFat: Double? = nil
    var avgCarbs: Double? = nil
    let calorieTarget: Double?
    let proteinTarget: Double?
    var fatTarget: Double? = nil
    var carbsTarget: Double? = nil
}

/// Why the backend picked the suggested metrics. Kept optional so older
/// responses without this field still decode.
struct GoalProgressAdjustmentBasis: Codable, Sendable {
    let previousWeeklyRateKg: Double?
    let newWeeklyRateKg: Double?
    let dailyDeltaKcal: Double?
    let paceSource: String?
    let warnings: [String]?
}

/// The plan proposal that belongs to the suggested adjustment, including the
/// recalculated target date.
struct GoalProgressAdjustmentPlan: Codable, Sendable {
    let weeklyRateKg: Double?
    let targetDate: String?
}

struct GoalProgressAdjustment: Codable, Sendable {
    let metrics: GoalMetrics
    let diff: [GoalMetricChange]
    let note: String?
    let basis: GoalProgressAdjustmentBasis?
    let suggestedPlan: GoalProgressAdjustmentPlan?

    init(
        metrics: GoalMetrics,
        diff: [GoalMetricChange],
        note: String?,
        basis: GoalProgressAdjustmentBasis? = nil,
        suggestedPlan: GoalProgressAdjustmentPlan? = nil
    ) {
        self.metrics = metrics
        self.diff = diff
        self.note = note
        self.basis = basis
        self.suggestedPlan = suggestedPlan
    }
}

struct GoalsProgressRecommendation: Codable, Sendable {
    let action: String?
    let text: String?
    let nothingToChange: Bool?
    let suggestedAdjustment: GoalProgressAdjustment?
    let canApply: Bool?
    let kind: String?
    let nextAvailableAt: String?
    var personalizationPending: Bool? = nil
    var macroWarnings: [String]? = nil
    var macroWarningText: String? = nil
    var microBlockReason: String? = nil

    var canApplyAdjustment: Bool { canApply == true }
}

/// Server-side conclusion about reaching the weight goal using the trend,
/// rather than a single (potentially noisy) weigh-in.
struct GoalsProgressAchievement: Codable, Sendable {
    let achieved: Bool
    let status: String
    let message: String
    let trendWeightKg: Double?
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let remainingKg: Double?
    let inRange: Bool?
    let stableInRange: Bool?
}

/// Distance from the server-calculated trend to the active target or
/// maintenance range. Values remain signed where the API defines a direction.
struct GoalsProgressToTarget: Codable, Sendable {
    let mode: String?
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let currentTrendWeightKg: Double?
    let remainingKg: Double?
    let deltaKg: Double?
    let distanceToRangeKg: Double?
    let inRange: Bool?
    let belowRange: Bool?
    let aboveRange: Bool?
    let toleranceKg: Double?
}

struct GoalsProgressGoal: Codable, Sendable {
    let type: Goal?
    let targetWeightKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let goalStartedAt: String?
    let mode: GoalMode?
}

struct GoalsProgress: Codable, Sendable {
    let period: ProgressPeriod?
    let status: String?
    let reason: String?
    let direction: String?
    let confidence: String?
    let metrics: GoalsProgressMetrics?
    let recommendation: GoalsProgressRecommendation?
    var microAdjustment: GoalProgressAdjustment? = nil
    let achievement: GoalsProgressAchievement?
    let progressToTarget: GoalsProgressToTarget?
    let estimatedCompletion: GoalEstimatedCompletion?
    let appliedGoals: GoalMetrics?
    let goal: GoalsProgressGoal?

    private enum CodingKeys: String, CodingKey {
        case period, status, reason, direction, confidence, metrics, recommendation
        case microAdjustment, achievement, progressToTarget, estimatedCompletion, appliedGoals, goal
    }

    init(
        period: ProgressPeriod?,
        status: String?,
        reason: String?,
        direction: String?,
        confidence: String?,
        metrics: GoalsProgressMetrics?,
        recommendation: GoalsProgressRecommendation?,
        microAdjustment: GoalProgressAdjustment? = nil,
        achievement: GoalsProgressAchievement?,
        progressToTarget: GoalsProgressToTarget?,
        estimatedCompletion: GoalEstimatedCompletion?,
        appliedGoals: GoalMetrics?,
        goal: GoalsProgressGoal?
    ) {
        self.period = period
        self.status = status
        self.reason = reason
        self.direction = direction
        self.confidence = confidence
        self.metrics = metrics
        self.recommendation = recommendation
        self.microAdjustment = microAdjustment
        self.achievement = achievement
        self.progressToTarget = progressToTarget
        self.estimatedCompletion = estimatedCompletion
        self.appliedGoals = appliedGoals
        self.goal = goal
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        period = try container.decodeIfPresent(ProgressPeriod.self, forKey: .period)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        direction = try container.decodeIfPresent(String.self, forKey: .direction)
        confidence = try container.decodeIfPresent(String.self, forKey: .confidence)
        metrics = try container.decodeIfPresent(GoalsProgressMetrics.self, forKey: .metrics)
        recommendation = try container.decodeIfPresent(GoalsProgressRecommendation.self, forKey: .recommendation)
        microAdjustment = try container.decodeIfPresent(GoalProgressAdjustment.self, forKey: .microAdjustment)
        achievement = try container.decodeIfPresent(GoalsProgressAchievement.self, forKey: .achievement)
        progressToTarget = try container.decodeIfPresent(GoalsProgressToTarget.self, forKey: .progressToTarget)
        estimatedCompletion = try container.decodeIfPresent(GoalEstimatedCompletion.self, forKey: .estimatedCompletion)
        appliedGoals = try container.decodeIfPresent(GoalMetrics.self, forKey: .appliedGoals)
        goal = try container.decodeIfPresent(GoalsProgressGoal.self, forKey: .goal)
    }
}

struct ProgressApplyRequest: Encodable, Sendable {
    let days: Int?
    let metrics: GoalMetrics?

    private enum CodingKeys: String, CodingKey {
        case days
        case metrics
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(days, forKey: .days)
        try container.encodeIfPresent(metrics, forKey: .metrics)
    }
}

struct ProgressSnoozeRequest: Encodable, Sendable {
    let days: Int?
}

struct ProgressSnoozeResponse: Decodable, Sendable {
    let snoozedUntil: String?
    let days: Int?
}

enum PersonalizeResult: Decodable, Sendable {
    case created(GoalRecommendation)
    case pendingExists(GoalRecommendation)
    case notDue(lastEvaluationAt: String?, nextAvailableAt: String?)
    case insufficientData
    case collectData
    case noChange

    private enum CodingKeys: String, CodingKey {
        case status
        case recommendation
        case lastEvaluationAt
        case nextAvailableAt
    }

    private enum StatusValue: String, Decodable {
        case created
        case pendingExists = "pending_exists"
        case notDue = "not_due"
        case insufficientData = "insufficient_data"
        case collectData = "collect_data"
        case noChange = "no_change"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(StatusValue.self, forKey: .status) {
        case .created:
            self = .created(
                try container.decode(GoalRecommendation.self, forKey: .recommendation)
            )
        case .pendingExists:
            self = .pendingExists(
                try container.decode(GoalRecommendation.self, forKey: .recommendation)
            )
        case .notDue:
            self = .notDue(
                lastEvaluationAt: try? container.decode(String.self, forKey: .lastEvaluationAt),
                nextAvailableAt: try? container.decode(String.self, forKey: .nextAvailableAt)
            )
        case .insufficientData:
            self = .insufficientData
        case .collectData:
            self = .collectData
        case .noChange:
            self = .noChange
        }
    }
}

extension UserGoals {
    func applying(_ metrics: GoalMetrics, source: String? = nil) -> UserGoals {
        UserGoals(
            id: id,
            userId: userId,
            dailyCaloriesGoal: metrics.dailyCaloriesGoal ?? dailyCaloriesGoal,
            dailyProteinGoal: metrics.dailyProteinGoal ?? dailyProteinGoal,
            dailyFatGoal: metrics.dailyFatGoal ?? dailyFatGoal,
            dailyCarbsGoal: metrics.dailyCarbsGoal ?? dailyCarbsGoal,
            dailyWaterGoal: metrics.dailyWaterGoal ?? dailyWaterGoal,
            dailyStepsGoal: metrics.dailyStepsGoal ?? dailyStepsGoal,
            dailyActiveCaloriesGoal: metrics.dailyActiveCaloriesGoal ?? dailyActiveCaloriesGoal,
            weeklyWorkoutsGoal: metrics.weeklyWorkoutsGoal ?? weeklyWorkoutsGoal,
            weeklyWorkoutMinutesGoal: metrics.weeklyWorkoutMinutesGoal ?? weeklyWorkoutMinutesGoal,
            nightlySleepMinMinutes: metrics.nightlySleepMinMinutes ?? nightlySleepMinMinutes,
            nightlySleepMaxMinutes: metrics.nightlySleepMaxMinutes ?? nightlySleepMaxMinutes,
            source: source ?? self.source,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
