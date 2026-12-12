import SwiftUI

enum GoalPlanCompletion: Equatable {
    case planUpdated
    case newCycle
    case automaticEnabled
}

/// Explicit completion state shown after the API applies a goal plan change.
struct GoalCycleStartedView: View {
    @Environment(\.locale) private var locale

    let goals: UserGoals
    let completion: GoalPlanCompletion
    let goal: Goal?
    let targetWeightKg: Double?
    let maintainWeightMinKg: Double?
    let maintainWeightMaxKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String
    let preview: GoalsPreview?
    let appliedChanges: [GoalChangeSummaryCard.Change]

    let prefsStore = PreferencesStore.shared

    private var preferredUnits: PreferredUnits { prefsStore.preferredUnits }
    let isApplyingAutomatic: Bool
    let onUseAutomatic: (() async -> Bool)?
    let isApplyingSuggestion: Bool
    let suggestionResolution: String?
    let onApplySuggestion: (() async -> Bool)?
    let onKeepSuggestion: (() async -> Bool)?
    let onDone: () -> Void

    private var isManual: Bool {
        goals.mode == .manual || goals.source == "user"
    }

    private var showsAutomaticOffer: Bool {
        completion == .planUpdated
            && isManual
            && onUseAutomatic != nil
            && suggestionResolution == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                completionHeader
                planSection
                planOutcomeSection
                if !appliedChanges.isEmpty {
                    GoalChangeSummaryCard(changes: appliedChanges)
                }
                if showsAutomaticOffer {
                    automaticOffer
                }
                goalsSection
                PrimaryButton(title: "Done", action: onDone)
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 24)
        }
        .scrollIndicators(.hidden)
    }

    private var completionHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(AppColors.success)
                .accessibilityHidden(true)

            Text(completionTitle)
                .font(AppTypography.heading1)
                .foregroundStyle(AppColors.textPrimary)

            Text(completionMessage)
                .font(.body)
                .foregroundStyle(AppColors.textSecondary)
        }
    }

    private var completionTitle: LocalizedStringKey {
        switch completion {
        case .newCycle:
            return "New goal cycle started"
        case .automaticEnabled:
            return "Automatic goals enabled"
        case .planUpdated:
            return "Goal plan updated"
        }
    }

    private var completionMessage: LocalizedStringKey {
        switch completion {
        case .newCycle:
            return "Your previous cycle is saved in history. Your daily goals below have been recalculated for the new plan."
        case .automaticEnabled:
            return "Your daily goals below were recalculated from your current profile and this plan."
        case .planUpdated:
            if isManual {
                return "Your plan is active. Your manual daily goals stay unchanged."
            }
            return "Your plan is active. We checked its pace and recalculated your daily goals where needed."
        }
    }

    private var automaticOffer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your manual daily goals were kept.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)

            Text("Recalculate them automatically for this plan?")
                .font(.footnote)
                .foregroundStyle(AppColors.textSecondary)

            Button(action: useAutomatic) {
                HStack {
                    if isApplyingAutomatic {
                        ProgressView()
                            .tint(AppColors.accent)
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(isApplyingAutomatic ? "Recalculating…" : "Use automatic goals")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(AppColors.accent.opacity(0.10))
                .clipShape(.rect(cornerRadius: AppRadius.small))
            }
            .disabled(isApplyingAutomatic)
        }
        .padding(12)
        .appCardSurface()
    }


        
    

    private func useAutomatic() {
        Task { _ = await onUseAutomatic?() }
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("New plan", systemImage: "target")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            LabeledContent("Direction") {
                Text(goal?.displayName ?? "Not set")
            }
            if let targetDescription {
                LabeledContent("Target", value: targetDescription)
            }
            if let weeklyRateKg, preview?.calories?.targetRateKgPerWeek == nil {
                LabeledContent("Weekly pace", value: paceText(weeklyRateKg))
            }
            if let targetDateDescription, preview?.estimatedCompletion == nil {
                LabeledContent("Target date", value: targetDateDescription)
            }
        }
        .font(.subheadline)
        .foregroundStyle(AppColors.textSecondary)
        .padding(16)
        .appCardSurface()
    }

    private var goalsSectionTitle: String {
        completion == .planUpdated && isManual
            ? "Current daily goals"
            : "Updated daily goals"
    }

    @ViewBuilder
    private var planOutcomeSection: some View {
        if let preview, let completion = preview.estimatedCompletion {
            GoalPlanTimelineCard(preview: preview, completion: completion)
        }
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(LocalizedStringKey(goalsSectionTitle), systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: 10
            ) {
                ForEach(goalRows, id: \.title) { row in
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: icon(for: row.title))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.accent)
                        Text(LocalizedStringKey(row.title))
                            .font(.footnote)
                            .foregroundStyle(AppColors.textSecondary)
                        Text(row.value)
                            .font(.subheadline.bold())
                            .foregroundStyle(AppColors.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                    .padding(14)
                    .appCardSurface(level: .inset)
                }
            }
        }
    }

    private var targetDescription: String? {
        let unit = UnitConversion.bodyWeightUnitLabel(preferred: preferredUnits)

        switch goal {
        case .lose, .gain:
            guard let targetWeightKg else { return nil }
            let value = UnitConversion.formatBodyWeight(
                kg: targetWeightKg,
                preferred: preferredUnits
            )
            return "\(value) \(unit)"
        case .maintain:
            guard let minimum = maintainWeightMinKg, let maximum = maintainWeightMaxKg else {
                return nil
            }
            let minText = UnitConversion.formatBodyWeight(kg: minimum, preferred: preferredUnits)
            let maxText = UnitConversion.formatBodyWeight(kg: maximum, preferred: preferredUnits)
            return "\(minText)–\(maxText) \(unit)"
        case nil:
            return nil
        }
    }

    private func paceText(_ kgPerWeek: Double) -> String {
        let display = UnitConversion.bodyWeightToDisplay(
            kg: kgPerWeek,
            preferred: preferredUnits
        )
        let value = display.formatted(
            .number
                .precision(.fractionLength(0...2))
                .locale(locale)
        )
        let unit = UnitConversion.bodyWeightUnitLabel(preferred: preferredUnits, locale: locale)
        return AppLocalization.string("\(value) \(unit)/week", locale: locale)
    }

    private var targetDateDescription: String? {
        displayDate(targetDate)
    }

    private func displayDate(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        guard let date = AppDate.dateOnlyFormatter().date(from: value) else { return value }
        return AppDate.displayFormatter("d MMM yyyy", locale: locale).string(from: date)
    }

    private func icon(for title: String) -> String {
        switch title {
        case "Calories": "flame.fill"
        case "Protein": "bolt.fill"
        case "Carbohydrates": "leaf.fill"
        case "Fat": "drop.fill"
        case "Water": "drop.fill"
        case "Steps": "figure.walk"
        default: "target"
        }
    }

    private var goalRows: [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []
        if let calories = goals.dailyCaloriesGoal {
            rows.append(("Calories", UnitConversion.formatEnergy(kcal: calories, preferred: preferredUnits, locale: locale)))
        }
        if let protein = goals.dailyProteinGoal {
            rows.append(("Protein", UnitConversion.formatMacro(grams: protein, preferred: preferredUnits, locale: locale)))
        }
        if let carbs = goals.dailyCarbsGoal {
            rows.append(("Carbohydrates", UnitConversion.formatMacro(grams: carbs, preferred: preferredUnits, locale: locale)))
        }
        if let fat = goals.dailyFatGoal {
            rows.append(("Fat", UnitConversion.formatMacro(grams: fat, preferred: preferredUnits, locale: locale)))
        }
        if let water = goals.dailyWaterGoal {
            rows.append(("Water", UnitConversion.formatAmount(grams: water, unit: "ml", preferred: preferredUnits, locale: locale)))
        }
        if let steps = goals.dailyStepsGoal {
            rows.append(("Steps", steps.formatted(.number.locale(locale))))
        }
        return rows
    }
}
