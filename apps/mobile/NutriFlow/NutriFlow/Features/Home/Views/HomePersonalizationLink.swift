import SwiftUI

/// A single, read-only line on Home that points to the goals manager.
/// Accepting or dismissing a recommendation intentionally lives in
/// `GoalsManagementView`, so browsing Home can never change the goal plan.
struct HomePersonalizationLink: View {
    let state: PersonalizationState?
    let onTap: () -> Void

    private var title: LocalizedStringKey? {
        if state?.pending != nil {
            return "New goal recommendation available"
        }
        if state?.personalizationDue == true {
            return "Your goals are ready for review"
        }
        guard let nextAvailableAt = state?.nextAvailableAt else { return nil }

        guard let date = Self.parseDate(nextAvailableAt) else {
            return "Next goal review"
        }
        let days = AppDate.calendar.dateComponents([.day], from: Date(), to: date).day ?? 0
        if days > 1 {
            return "Next goal review in \(days) days"
        }
        if days == 1 {
            return "Next goal review tomorrow"
        }
        return "Next goal review soon"
    }

    private var icon: String {
        if state?.pending != nil { return "sparkles" }
        if state?.personalizationDue == true { return "bell.badge" }
        return "clock.badge.checkmark"
    }

    var body: some View {
        Group {
            if let title {
                Button(action: onTap) {
                    HStack(spacing: 10) {
                        Image(systemName: icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.accent)
                            .frame(width: 28)

                        Text(title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppColors.textPrimary)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .appCardSurface(level: .inset)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func parseDate(_ value: String) -> Date? {
        let withFractionalSeconds = ISO8601DateFormatter()
        withFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFractionalSeconds.date(from: value)
            ?? ISO8601DateFormatter().date(from: value)
    }
}

#Preview("Pending recommendation") {
    HomePersonalizationLink(
        state: PersonalizationState(
            pending: PreviewRecommendation.make(),
            personalizationDue: false,
            nextAvailableAt: nil
        ),
        onTap: {}
    )
    .padding(.horizontal, AppSpacing.paddingHorizontal)
    .background(AppColors.background)
    .preferredColorScheme(.dark)
}

#Preview("Review due") {
    HomePersonalizationLink(
        state: PersonalizationState(
            pending: nil,
            personalizationDue: true,
            nextAvailableAt: nil
        ),
        onTap: {}
    )
    .padding(.horizontal, AppSpacing.paddingHorizontal)
    .background(AppColors.background)
    .preferredColorScheme(.dark)
}

#Preview("Waiting for next review") {
    HomePersonalizationLink(
        state: PersonalizationState(
            pending: nil,
            personalizationDue: false,
            nextAvailableAt: Date().addingTimeInterval(5 * 86_400).ISO8601Format()
        ),
        onTap: {}
    )
    .padding(.horizontal, AppSpacing.paddingHorizontal)
    .background(AppColors.background)
    .preferredColorScheme(.dark)
}

private enum PreviewRecommendation {
    static func make() -> GoalRecommendation {
        let metrics = GoalMetrics(
            dailyCaloriesGoal: 2200,
            dailyProteinGoal: 150,
            dailyFatGoal: 65,
            dailyCarbsGoal: 250,
            dailyWaterGoal: 3000,
            dailyStepsGoal: 8000,
            dailyActiveCaloriesGoal: 500,
            weeklyWorkoutsGoal: 5,
            weeklyWorkoutMinutesGoal: 155,
            nightlySleepMinMinutes: 234,
            nightlySleepMaxMinutes: 500
        )
        return GoalRecommendation(
            id: "rec-1",
            userId: "1",
            status: "pending",
            previousGoals: metrics,
            recommendedGoals: metrics,
            analysisPeriodStart: "2026-09-03",
            analysisPeriodEnd: "2026-09-17",
            reasons: [],
            confidence: RecommendationConfidence(
                level: "high",
                dataQualityScore: 0.87,
                trackedDays: 14,
                weightLogsCount: 3,
                activityDays: 12,
                workoutCount: 4,
                sleepNights: 14,
                adherenceStepsPct: 0.72,
                weightTrendKgPerWeek: nil
            ),
            createdAt: "2026-09-17T08:00:00Z",
            expiresAt: "2026-09-24T08:00:00Z",
            acceptedAt: nil,
            dismissedAt: nil,
            suggestedPlan: nil
        )
    }
}
