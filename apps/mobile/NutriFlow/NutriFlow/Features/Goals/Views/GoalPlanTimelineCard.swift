import SwiftUI

/// Presents the API's safe, applied plan rather than echoing the form values.
struct GoalPlanTimelineCard: View {
    @Environment(\.locale) private var locale
    let preview: GoalsPreview
    let completion: GoalEstimatedCompletion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Plan timeline", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            if let rate = appliedRate {
                timelineRow(
                    title: "Applied weekly pace",
                    value: weeklyPaceText(rate),
                    systemImage: "figure.run"
                )
            }

            if let targetDate = displayDate(preview.basis?.targetDate) {
                timelineRow(
                    title: "Your target date",
                    value: targetDate,
                    systemImage: "calendar"
                )
            }

            timelineRow(
                title: "Estimated completion",
                value: displayDate(completion.plannedDate ?? completion.byTrendDate) ?? AppLocalization.string("Calculated from your pace", locale: locale),
                systemImage: "calendar.badge.clock"
            )

            Label { Text(LocalizedStringKey(explanation)) } icon: { Image(systemName: messageIcon) }
                .font(.footnote)
                .foregroundStyle(messageColor)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCardSurface(level: .inset)
        }
        .padding(16)
        .appCardSurface()
    }

    private var appliedRate: Double? {
        preview.calories?.targetRateKgPerWeek
            ?? completion.targetRateKgPerWeek
            ?? preview.basis?.weeklyRateKg
    }

    private var warnings: Set<String> {
        Set(preview.calories?.warnings ?? [])
    }

    private var isSafetyAdjustment: Bool {
        warnings.contains("target_rate_limited_to_safe_maximum")
            || warnings.contains("derived_rate_limited_to_safe_maximum")
            || warnings.contains("target_rate_increased_to_safe_minimum")
            || warnings.contains("derived_rate_increased_to_safe_minimum")
    }

    private var explanation: String {
        let pace = appliedRate.map(weeklyPaceText) ?? AppLocalization.string("the recommended rate", locale: locale)

        if warnings.contains("target_rate_limited_to_safe_maximum")
            || warnings.contains("derived_rate_limited_to_safe_maximum") {
            return AppLocalization.string("Your selected date would require a faster pace than is considered safe. The plan uses a safer pace of \(pace).", locale: locale)
        }
        if warnings.contains("target_rate_increased_to_safe_minimum")
            || warnings.contains("derived_rate_increased_to_safe_minimum") {
            return AppLocalization.string("Your selected date would require a pace below the safe minimum. The plan uses \(pace) instead.", locale: locale)
        }
        switch preview.calories?.paceSource {
        case "explicit_rate":
            return AppLocalization.string("Your selected weekly pace takes priority over the target date, so the estimate follows that pace.", locale: locale)
        case "target_date":
            return AppLocalization.string("The weekly pace was calculated from your target date. This is still an estimate.", locale: locale)
        default:
            return AppLocalization.string("This estimate is based on your current weight, target, and selected pace.", locale: locale)
        }
    }

    private var messageIcon: String {
        isSafetyAdjustment ? "shield.lefthalf.filled" : "info.circle.fill"
    }

    private var messageColor: Color {
        isSafetyAdjustment ? AppColors.warning : AppColors.textSecondary
    }

    private func timelineRow(title: LocalizedStringResource, value: String, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(AppColors.accent)
                .frame(width: 20)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func weeklyPaceText(_ rate: Double) -> String {
        UnitConversion.formatWeeklyRate(
            kgPerWeek: rate,
            preferred: PreferencesStore.shared.preferredUnits,
            locale: locale
        )
    }

    private func displayDate(_ value: String?) -> String? {
        guard let value else { return nil }
        let date = AppDate.dateOnlyFormatter().date(from: value) ?? AppDate.parseISO(value)
        guard let date else { return value }
        return AppDate.displayFormatter("d MMMM yyyy", locale: locale).string(from: date)
    }
}
