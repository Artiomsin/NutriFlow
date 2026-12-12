//
//  DailySummaryCard.swift
//  Nutriflow
//
//  Created by Artem on 20.05.26.
//

import SwiftUI

struct DailySummaryCard: View {
    @Environment(\.locale) private var locale

    let summary: DailySummary
    let goals: UserGoals?

    @State private var prefsStore = PreferencesStore.shared

    var body: some View {

        VStack(alignment: .leading, spacing: 14) {

            Text("Today Summary")
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)

            Text(UnitConversion.formatEnergy(kcal: summary.totalCalories, preferred: prefsStore.preferredUnits, locale: locale))
                .font(AppTypography.displayLarge)
                .foregroundColor(AppColors.accent)

            if let goals = goals {
                GoalProgressRow(
                    current: UnitConversion.formatEnergyValue(kcal: summary.totalCalories, preferred: prefsStore.preferredUnits),
                    goal: goals.dailyCaloriesGoal.map { UnitConversion.formatEnergyValue(kcal: $0, preferred: prefsStore.preferredUnits) },
                    label: "Calories",
                    color: .orange,
                    unit: UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits, locale: locale),
                    displayCurrent: UnitConversion.formatEnergyValueText(kcal: summary.totalCalories, preferred: prefsStore.preferredUnits, locale: locale),
                    displayGoal: goals.dailyCaloriesGoal.map { UnitConversion.formatEnergyValueText(kcal: $0, preferred: prefsStore.preferredUnits, locale: locale) }
                )
                GoalProgressRow(
                    current: summary.totalProtein,
                    goal: goals.dailyProteinGoal,
                    label: "Protein",
                    color: .blue,
                    unit: "",
                    displayCurrent: UnitConversion.formatMacro(grams: summary.totalProtein, preferred: prefsStore.preferredUnits, locale: locale),
                    displayGoal: goals.dailyProteinGoal.map { UnitConversion.formatMacro(grams: $0, preferred: prefsStore.preferredUnits, locale: locale) }
                )
                GoalProgressRow(
                    current: summary.totalFat,
                    goal: goals.dailyFatGoal,
                    label: "Fat",
                    color: .green,
                    unit: "",
                    displayCurrent: UnitConversion.formatMacro(grams: summary.totalFat, preferred: prefsStore.preferredUnits, locale: locale),
                    displayGoal: goals.dailyFatGoal.map { UnitConversion.formatMacro(grams: $0, preferred: prefsStore.preferredUnits, locale: locale) }
                )
                GoalProgressRow(
                    current: summary.totalCarbs,
                    goal: goals.dailyCarbsGoal,
                    label: "Carbs",
                    color: .purple,
                    unit: "",
                    displayCurrent: UnitConversion.formatMacro(grams: summary.totalCarbs, preferred: prefsStore.preferredUnits, locale: locale),
                    displayGoal: goals.dailyCarbsGoal.map { UnitConversion.formatMacro(grams: $0, preferred: prefsStore.preferredUnits, locale: locale) }
                )
                GoalProgressRow(
                    current: Double(summary.totalWaterMl),
                    goal: goals.dailyWaterGoal.map(Double.init),
                    label: "Water",
                    color: .cyan,
                    unit: "",
                    displayCurrent: UnitConversion.formatAmount(grams: summary.totalWaterMl, unit: "ml", preferred: prefsStore.preferredUnits, locale: locale),
                    displayGoal: goals.dailyWaterGoal.map { UnitConversion.formatAmount(grams: $0, unit: "ml", preferred: prefsStore.preferredUnits, locale: locale) }
                )
            } else {
                Text("Water: \(UnitConversion.formatAmount(grams: summary.totalWaterMl, unit: "ml", preferred: prefsStore.preferredUnits, locale: locale))")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            }

            HStack(spacing: 12) {

                MacroBadge(title: "P", value: UnitConversion.formatMacro(grams: summary.totalProtein, preferred: prefsStore.preferredUnits, locale: locale))
                MacroBadge(title: "F", value: UnitConversion.formatMacro(grams: summary.totalFat, preferred: prefsStore.preferredUnits, locale: locale))
                MacroBadge(title: "C", value: UnitConversion.formatMacro(grams: summary.totalCarbs, preferred: prefsStore.preferredUnits, locale: locale))

                Spacer()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardSurface(level: .prominent)
    }
}
