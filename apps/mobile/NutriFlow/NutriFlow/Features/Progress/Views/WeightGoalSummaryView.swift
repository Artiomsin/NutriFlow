import SwiftUI

/// Compact goal context for the weight journey. It uses the server-calculated
/// trend and estimate instead of deriving another result from visible points.
struct WeightGoalSummaryView: View {
    @Environment(\.locale) private var locale
    let latestWeightKg: Double?
    let progress: GoalsProgress?

    @State private var preferencesStore = PreferencesStore.shared

    private var unit: String {
        UnitConversion.bodyWeightUnitLabel(preferred: preferencesStore.preferredUnits, locale: locale)
    }

    var body: some View {
        if let progress, let goal = progress.goal {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Goal", systemImage: "target")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                    Spacer()
                    statusBadge(progress.status)
                }

                if let targetWeightKg = goal.targetWeightKg {
                    Text(weightJourneyText(current: latestWeightKg, target: targetWeightKg))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                } else if goal.type == .maintain,
                          let achievement = progress.achievement,
                          let minimum = achievement.targetWeightMinKg,
                          let maximum = achievement.targetWeightMaxKg {
                    Text("Maintain \(weightText(minimum))–\(weightText(maximum))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                }

                if let message = progress.achievement?.message, !message.isEmpty {
                    Text(AppLocalization.serverText(message, locale: locale))
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let distance = progressToTargetText(progress.progressToTarget) {
                    Label(distance, systemImage: "arrow.left.and.right")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppColors.textSecondary)
                }

                if let completion = progress.estimatedCompletion {
                    HStack(spacing: 12) {
                        if let estimated = dateText(completion.byTrendDate) {
                            detail(title: "Estimated", value: estimated)
                        }
                        if let target = dateText(goal.targetDate) {
                            detail(title: "Target date", value: target)
                        }
                    }
                } else if let target = dateText(goal.targetDate) {
                    detail(title: "Target date", value: target)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
        }
    }

    private func statusBadge(_ status: String?) -> some View {
        Text(statusTitle(status))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(statusColor(status))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(statusColor(status).opacity(0.12))
            .clipShape(Capsule())
    }

    private func detail(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
                .textCase(.uppercase)
            Text(value)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
        }
    }

    private func weightJourneyText(current: Double?, target: Double) -> String {
        guard let current else {
            return AppLocalization.string( "Target: \(weightText(target))", locale: locale)
        }
        return AppLocalization.string( "\(weightText(current)) → \(weightText(target))", locale: locale)
    }

    private func weightText(_ kilograms: Double) -> String {
        "\(UnitConversion.formatBodyWeight(kg: kilograms, preferred: preferencesStore.preferredUnits)) \(unit)"
    }

    private func progressToTargetText(_ progress: GoalsProgressToTarget?) -> String? {
        guard let progress else { return nil }

        if progress.inRange == true {
            return AppLocalization.string( "You are in your maintenance range", locale: locale)
        }

        if let distance = progress.distanceToRangeKg {
            return AppLocalization.string( "\(weightText(abs(distance))) to your maintenance range", locale: locale)
        }

        if let remaining = progress.remainingKg {
            return AppLocalization.string( "\(weightText(abs(remaining))) remaining to your target", locale: locale)
        }

        if let delta = progress.deltaKg {
            return AppLocalization.string( "\(weightText(abs(delta))) from your target", locale: locale)
        }

        return nil
    }

    private func dateText(_ value: String?) -> String? {
        guard let value,
              let date = AppDate.dateOnlyFormatter().date(from: String(value.prefix(10))) else {
            return nil
        }
        return AppDate.displayFormatter("d MMM", locale: locale).string(from: date)
    }

    private func statusTitle(_ status: String?) -> String {
        switch status {
        case "on_track": AppLocalization.string( "On track", locale: locale)
        case "slightly_off": AppLocalization.string( "Off pace", locale: locale)
        case "off_track": AppLocalization.string( "Review plan", locale: locale)
        default: AppLocalization.string( "More data needed", locale: locale)
        }
    }

    private func statusColor(_ status: String?) -> Color {
        switch status {
        case "on_track": AppColors.success
        case "slightly_off": AppColors.warning
        case "off_track": AppColors.error
        default: AppColors.accent
        }
    }
}
