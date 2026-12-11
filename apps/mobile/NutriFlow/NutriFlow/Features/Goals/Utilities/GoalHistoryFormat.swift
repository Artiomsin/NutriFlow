import Foundation
import SwiftUI


enum GoalHistoryFormat {
    private static let metrics = [
        "dailyCaloriesGoal",
        "dailyProteinGoal",
        "dailyFatGoal",
        "dailyCarbsGoal",
        "dailyWaterGoal",
        "dailyStepsGoal",
        "dailyActiveCaloriesGoal",
        "weeklyWorkoutsGoal",
        "weeklyWorkoutMinutesGoal",
        "nightlySleepMinMinutes",
        "nightlySleepMaxMinutes"
    ]

    private static let planMetrics = [
        "targetWeightKg",
        "targetWeightMinKg",
        "targetWeightMaxKg",
        "weeklyRateKg",
        "targetDate"
    ]

    static func order(of metric: String) -> Int {
        metrics.firstIndex(of: metric) ?? metrics.count
    }

    static func planOrder(of metric: String) -> Int {
        planMetrics.firstIndex(of: metric) ?? planMetrics.count
    }

    /// Localized key for standalone `Text` displays.
    static func metricLabel(_ metric: String) -> LocalizedStringKey {
        switch metric {
        case "dailyCaloriesGoal": return "Calories"
        case "dailyProteinGoal": return "Protein"
        case "dailyFatGoal": return "Fat"
        case "dailyCarbsGoal": return "Carbs"
        case "dailyWaterGoal": return "Water"
        case "dailyStepsGoal": return "Steps"
        case "dailyActiveCaloriesGoal": return "Active calories"
        case "weeklyWorkoutsGoal": return "Workouts / week"
        case "weeklyWorkoutMinutesGoal": return "Workout minutes / week"
        case "nightlySleepMinMinutes": return "Sleep min / night"
        case "nightlySleepMaxMinutes": return "Sleep max / night"
        default: return LocalizedStringKey(metric)
        }
    }

    /// Resolved label for embedding into a larger localized message.
    static func metricLabel(_ metric: String, locale: Locale) -> String {
        switch metric {
        case "dailyCaloriesGoal": return AppLocalization.string( "Calories", locale: locale)
        case "dailyProteinGoal": return AppLocalization.string( "Protein", locale: locale)
        case "dailyFatGoal": return AppLocalization.string( "Fat", locale: locale)
        case "dailyCarbsGoal": return AppLocalization.string( "Carbs", locale: locale)
        case "dailyWaterGoal": return AppLocalization.string( "Water", locale: locale)
        case "dailyStepsGoal": return AppLocalization.string( "Steps", locale: locale)
        case "dailyActiveCaloriesGoal": return AppLocalization.string( "Active calories", locale: locale)
        case "weeklyWorkoutsGoal": return AppLocalization.string( "Workouts / week", locale: locale)
        case "weeklyWorkoutMinutesGoal": return AppLocalization.string( "Workout minutes / week", locale: locale)
        case "nightlySleepMinMinutes": return AppLocalization.string( "Sleep min / night", locale: locale)
        case "nightlySleepMaxMinutes": return AppLocalization.string( "Sleep max / night", locale: locale)
        default: return metric
        }
    }

    static func planLabel(_ metric: String) -> LocalizedStringKey {
        switch metric {
        case "targetWeightKg": return "Target weight"
        case "targetWeightMinKg": return "Min target"
        case "targetWeightMaxKg": return "Max target"
        case "weeklyRateKg": return "Weekly pace"
        case "targetDate": return "Target date"
        default: return LocalizedStringKey(metric)
        }
    }

    static func sourceLabel(_ source: String, reason: String? = nil) -> LocalizedStringKey {
        // Older versions stored suggestion applies with `initial` source.
        // Treat them as manual so historical events stay correctly classified.
        if let reason, isManualReason(reason) {
            return "Manual"
        }

        switch source.lowercased() {
        case "initial": return "Automatic"
        case "user": return "Manual"
        case "personalized": return "Personalized"
        default: return "Auto"
        }
    }

    static func reasonLabel(_ reason: String?) -> LocalizedStringKey? {
        guard let reason, !reason.isEmpty else { return nil }

        if reason.hasPrefix("new_cycle_") {
            return "Started a new goal cycle"
        }

        switch reason {
        case "recommendation_accepted":
            return "Updated from a personalized recommendation"
        case "user_edit":
            return "Updated manually"
        case "suggestion_applied":
            return "Applied suggested values"
        case "suggestion_partially_applied":
            return "Applied selected suggested values"
        case "manual_reset_to_automatic":
            return "Switched to automatic goals"
        case "profile_recalculation", "profile_changed", "weight_changed":
            return "Recalculated from profile and weight"
        case "personalized_profile_recalculation":
            return "Recalculated while keeping recommendation adjustments"
        case "progress_adjustment_applied":
            return "Applied a progress recommendation"
        case "initial_calculation":
            return "Initial automatic calculation"
        default:
            return "error.unknown.title"
        }
    }

    private static func isManualReason(_ reason: String) -> Bool {
        reason == "user_edit"
            || reason == "suggestion_applied"
            || reason == "suggestion_partially_applied"
    }

    private static func localizedUnit(_ key: String, locale: Locale) -> String {
        AppLocalization.string( String.LocalizationValue(key), locale: locale)
    }

    static func value(
        _ metric: String,
        _ value: Double?,
        preferredUnits: PreferredUnits,
        locale: Locale = AppLocale.current
    ) -> String {
        guard let value else { return "—" }
        let number = value.formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )

        switch metric {
        case "dailyCaloriesGoal", "dailyActiveCaloriesGoal":
            let unit = preferredUnits.energy == .kj
                ? localizedUnit("kJ", locale: locale)
                : localizedUnit("kcal", locale: locale)
            return "\(UnitConversion.formatEnergyValueText(kcal: value, preferred: preferredUnits, locale: locale)) \(unit)"
        case "dailyProteinGoal", "dailyFatGoal", "dailyCarbsGoal":
            switch preferredUnits.weight {
            case .imperial:
                return UnitConversion.formatMacro(grams: value, preferred: preferredUnits, locale: locale)
            case .metric:
                if value >= 1000 {
                    return "\(UnitConversion.formatKilogramValue(value / 1000, locale: locale))\u{00A0}\(localizedUnit("kg", locale: locale))"
                }
                return "\(UnitConversion.formatMetricValue(value, locale: locale))\u{00A0}\(localizedUnit("g", locale: locale))"
            }
        case "dailyWaterGoal":
            switch preferredUnits.volume {
            case .imperial:
                return UnitConversion.formatAmount(
                    grams: value,
                    unit: "ml",
                    preferred: preferredUnits,
                    locale: locale
                )
            case .metric:
                if value >= 1000 {
                    return "\(UnitConversion.formatMetricValue(value / 1000, locale: locale)) \(localizedUnit("l", locale: locale))"
                }
                return "\(UnitConversion.formatMetricValue(value, locale: locale)) \(localizedUnit("ml", locale: locale))"
            }
        case "weeklyWorkoutMinutesGoal",
             "nightlySleepMinMinutes",
             "nightlySleepMaxMinutes":
            return "\(number) \(localizedUnit("min", locale: locale))"
        default:
            return number
        }
    }

    static func planValue(
        _ metric: String,
        _ value: GoalHistoryValue,
        preferredUnits: PreferredUnits,
        locale: Locale = AppLocale.current
    ) -> String {
        switch value {
        case .none:
            return "—"
        case .text(let text):
            guard metric == "targetDate",
                  let date = AppDate.dateOnlyFormatter().date(from: text) else {
                return text
            }
            return AppDate.displayFormatter("d MMM yyyy", locale: locale).string(from: date)
        case .number(let number):
            switch metric {
            case "targetWeightKg", "targetWeightMinKg", "targetWeightMaxKg":
                let text = UnitConversion.formatBodyWeight(
                    kg: number,
                    preferred: preferredUnits,
                    locale: locale
                )
                let unit = preferredUnits.weight == .imperial
                    ? AppLocalization.string("lb", locale: locale)
                    : localizedUnit("kg", locale: locale)
                return "\(text) \(unit)"
            case "weeklyRateKg":
                let display = UnitConversion.bodyWeightToDisplay(
                    kg: number,
                    preferred: preferredUnits
                )
                let text = display.formatted(
                    .number
                        .precision(.fractionLength(0...2))
                        .locale(locale)
                )
                let unit = preferredUnits.weight == .imperial
                    ? AppLocalization.string("lb", locale: locale)
                    : localizedUnit("kg", locale: locale)
                return AppLocalization.string( "\(text) \(unit)/week", locale: locale)
            default:
                return number.formatted(
                    .number
                        .precision(.fractionLength(0...1))
                        .locale(locale)
                )
            }
        }
    }
}
