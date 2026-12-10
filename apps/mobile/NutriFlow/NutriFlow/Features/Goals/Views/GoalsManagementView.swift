import SwiftUI

struct GoalsManagementView: View {
    private struct GoalDraftSnapshot: Equatable {
        let calories: Double
        let protein: Double
        let fat: Double
        let carbs: Double
        let water: Int
        let steps: Int
        let activeCalories: Int
        let workouts: Int
        let workoutMinutes: Int
        let sleepMinMinutes: Int
        let sleepMaxMinutes: Int
    }

    private enum Field: Hashable {
        case calories
        case protein
        case fat
        case carbs
        case water
        case steps
        case activeCalories
        case workouts
        case workoutMinutes
        case sleepMin
        case sleepMax
    }

    @FocusState private var focusedField: Field?

    @Bindable var goalsVM: GoalsViewModel
    let onEditPlan: (() -> Void)?

    init(goalsVM: GoalsViewModel, onEditPlan: (() -> Void)? = nil) {
        self.goalsVM = goalsVM
        self.onEditPlan = onEditPlan
    }

    @State private var isSaving = false
    @State private var successMessage: String?
    @State private var history: [GoalVersionEntry] = []
    @State private var historyNextCursor: String?
    @State private var isLoadingMoreHistory = false
    @State private var lastSeededGoals: UserGoals?
    @State private var lastSeededDrafts: GoalDraftSnapshot?

    @State private var calories = 2200.0
    @State private var protein = 150.0
    @State private var fat = 65.0
    @State private var carbs = 250.0
    @State private var water = 3000
    @State private var steps = 8000
    @State private var activeCalories = 500
    @State private var workouts = 5
    @State private var workoutMinutes = 155
    @State private var sleepMinMinutes = 240
    @State private var sleepMaxMinutes = 510

    private var currentGoals: UserGoals? {
        if case .loaded(let goals) = goalsVM.state {
            return goals
        }
        return nil
    }

    private var hasFixedFields: Bool {
        let fixed = currentGoals?.fixedMetrics ?? []
        let overrides = currentGoals?.manualOverrides ?? [:]
        return !fixed.isEmpty || !overrides.isEmpty
    }

    private var isLegacyManualMode: Bool {
        currentGoals?.mode == .manual && !hasFixedFields
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            mainContent
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.background)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onDisappear {
            focusedField = nil
        }
        .task {
            await goalsVM.loadPersonalization()
            await goalsVM.loadGoals()
            seedDrafts()
            await loadHistory()
        }
        .onChange(of: currentGoals) { _, _ in
            seedDrafts()
            Task {
                await loadHistory(forceNetwork: true)
            }
        }
        .onChange(of: goalsVM.progressRefreshState?.goalsRevision ?? 0) { _, _ in
            Task {
                await goalsVM.loadGoals(forceRefresh: true)
                seedDrafts()
                await loadHistory(forceNetwork: true)
            }
        }
        .onChange(of: successMessage) { _, message in
            guard message != nil else { return }

            Task {
                try? await Task.sleep(for: .seconds(2))
                successMessage = nil
            }
        }
    }

    private var mainContent: some View {
        VStack(spacing: 24) {
            header
            planEditorButton
            planSummary
            modeControlSection
            goalsErrorSection
            personalizationSection
            nutritionSection
            activitySection
            sleepSection
            saveButton
            historySection
        }
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .padding(.bottom, 40)
        .dismissKeyboardOnTap(focus: $focusedField)
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Goals")
                .font(AppTypography.heading1)
                .foregroundColor(AppColors.textPrimary)
                .padding(.top, AppSpacing.headerPaddingTop)

            Text("Manage your daily targets")
                .font(.footnote)
                .foregroundColor(AppColors.textSecondary)

            sourceBadge
        }
    }

    @ViewBuilder
    private var sourceBadge: some View {
        if currentGoals != nil {
            Text(isLegacyManualMode ? "Manual" : "Automatic")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppColors.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AppColors.accent.opacity(0.12))
                .clipShape(.rect(cornerRadius: AppRadius.chip))
        }
    }

    @ViewBuilder
    private var planEditorButton: some View {
        if let onEditPlan {
            Button(action: onEditPlan) {
                HStack(spacing: 14) {
                    Image(systemName: "target")
                        .font(.title3)
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Goal plan")
                            .font(.headline)
                            .foregroundStyle(AppColors.textPrimary)

                        Text("Direction, target weight, pace and date")
                            .font(.footnote)
                            .foregroundStyle(AppColors.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppColors.textTertiary)
                }
                .padding(16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .appGlassSurface()
        }
    }

    @ViewBuilder
    private var planSummary: some View {
        if let goals = currentGoals {
            GoalPlanSummaryCard(
                goals: goals,
                preview: goalsVM.preview,
                isProcessing: goalsVM.isUpdatingGoals,
                onClearOverride: { metric in
                    await clearOverride(for: metric)
                }
            )
        }
    }

    @ViewBuilder
    private var goalsErrorSection: some View {
        if case .error(let error) = goalsVM.state {
            ErrorView(error: error) {
                goalsVM.retryGoals()
            }
        }
    }

    private var personalizationSection: some View {
        GoalPersonalizationSection(
            state: goalsVM.personalizationState,
            goals: currentGoals,
            isProcessing: goalsVM.isProcessingPersonalization,
            error: goalsVM.personalizationError,
            onRetry: {
                goalsVM.retryPersonalization()
            },
            onRequest: {
                Task {
                    await goalsVM.requestPersonalization()
                }
            },
            onAccept: { recommendation in
                Task {
                    let accepted = await goalsVM.acceptRecommendation(recommendation)

                    if accepted {
                        seedDrafts()
                        await loadHistory(forceNetwork: true)
                    }
                }
            },
            onDismiss: { recommendation in
                Task {
                    await goalsVM.dismissRecommendation(recommendation)
                }
            }
        )
    }

    private var modeControlSection: some View {
        Group {
            if currentGoals != nil {
                modeControlContent
            }
        }
    }

    private var modeControlContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isLegacyManualMode ? "Manual mode" : "Automatic mode")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)

                    Text(modeControlDescription)
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if goalsVM.isUpdatingGoals {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if isLegacyManualMode {
                Button("Return to automatic", action: returnToAutomatic)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(AppColors.accent)
                    .background(AppColors.accent.opacity(0.12))
                    .clipShape(.rect(cornerRadius: AppRadius.small))
                    .disabled(goalsVM.isUpdatingGoals)
            } else {
                Button("Enter manual mode", action: enterManualMode)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(AppColors.accentOnPrimary)
                    .background(AppColors.accent)
                    .clipShape(.rect(cornerRadius: AppRadius.small))
                    .disabled(goalsVM.isUpdatingGoals)

                if hasFixedFields {
                    Button("Clear fixed fields", action: clearFixedFields)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(AppColors.accent)
                        .background(AppColors.accent.opacity(0.12))
                        .clipShape(.rect(cornerRadius: AppRadius.small))
                        .disabled(goalsVM.isUpdatingGoals)
                }
            }

            if isLegacyManualMode {
                Text("In manual mode goals are not auto-recalculated from weight/profile. You can still edit and save any values.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if hasFixedFields {
                Text("Automatic mode is on. Fixed fields stay as you set them; other fields keep recalculating automatically.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("In automatic mode goals are recalculated from your profile and progress. You can fix individual fields by editing and saving them.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appGlassSurface()
    }

    private var modeControlDescription: String {
        if isLegacyManualMode {
            return "Manual mode is on. Goals will not be recalculated automatically from weight or profile changes."
        }

        if hasFixedFields {
            let count = Set(
                (currentGoals?.fixedMetrics ?? [])
                + Array((currentGoals?.manualOverrides ?? [:]).keys)
            ).count

            return "Automatic mode with \(count) fixed field\(count == 1 ? "" : "s"). Fixed fields stay as you set them."
        }

        return "Goals are recalculated automatically from your profile and progress."
    }

    private var nutritionSection: some View {
        groupedSection(title: "Nutrition") {
            nutritionStepperRow(
                label: "Calories",
                caption: "per day",
                value: $calories,
                range: 1_000...5_000,
                step: 50,
                unit: UnitConversion.formatEnergyUnit(preferred: PreferencesStore.shared.preferredUnits),
                field: "dailyCaloriesGoal",
                focus: .calories,
                errorMessage: goalsVM.fieldErrors["dailyCaloriesGoal"]
            )

            divider

            nutritionStepperRow(
                label: "Protein",
                caption: "per day",
                value: $protein,
                range: 30...300,
                step: 5,
                unit: "g",
                field: "dailyProteinGoal",
                focus: .protein,
                errorMessage: goalsVM.fieldErrors["dailyProteinGoal"]
            )

            divider

            nutritionStepperRow(
                label: "Fat",
                caption: "per day",
                value: $fat,
                range: 20...200,
                step: 5,
                unit: "g",
                field: "dailyFatGoal",
                focus: .fat,
                errorMessage: goalsVM.fieldErrors["dailyFatGoal"]
            )

            divider

            nutritionStepperRow(
                label: "Carbs",
                caption: "per day",
                value: $carbs,
                range: 50...600,
                step: 5,
                unit: "g",
                field: "carbs",
                focus: .carbs,
                errorMessage: goalsVM.fieldErrors["dailyCarbsGoal"]
            )

            divider

            stepperRow(
                label: "Water",
                caption: "per day",
                value: $water,
                range: 500...6000,
                step: 100,
                unit: "ml",
                field: "dailyWaterGoal",
                focus: .water,
                errorMessage: goalsVM.fieldErrors["dailyWaterGoal"]
            )
        }
    }

    private var activitySection: some View {
        groupedSection(title: "Activity") {
            stepperRow(
                label: "Steps",
                caption: "per day",
                value: $steps,
                range: 1000...30000,
                step: 500,
                unit: "steps",
                field: "dailyStepsGoal",
                focus: .steps,
                errorMessage: goalsVM.fieldErrors["dailyStepsGoal"]
            )

            divider

            stepperRow(
                label: "Active\ncalories",
                caption: "per day",
                value: $activeCalories,
                range: 100...3000,
                step: 50,
                unit: UnitConversion.formatEnergyUnit(preferred: PreferencesStore.shared.preferredUnits),
                field: "dailyActiveCaloriesGoal",
                focus: .activeCalories,
                errorMessage: goalsVM.fieldErrors["dailyActiveCaloriesGoal"]
            )

            divider

            stepperRow(
                label: "Workouts",
                caption: "per week",
                value: $workouts,
                range: 1...14,
                step: 1,
                unit: "",
                field: "weeklyWorkoutsGoal",
                focus: .workouts,
                errorMessage: goalsVM.fieldErrors["weeklyWorkoutsGoal"]
            )

            divider

            stepperRow(
                label: "Workout\nminutes",
                caption: "per week",
                value: $workoutMinutes,
                range: 15...900,
                step: 15,
                unit: "min",
                field: "weeklyWorkoutMinutesGoal",
                focus: .workoutMinutes,
                errorMessage: goalsVM.fieldErrors["weeklyWorkoutMinutesGoal"]
            )
        }
    }

    private var sleepSection: some View {
        groupedSection(title: "Sleep") {
            stepperRow(
                label: "Min sleep",
                caption: "per night",
                value: $sleepMinMinutes,
                range: 180...720,
                step: 30,
                unit: "min",
                field: "nightlySleepMinMinutes",
                focus: .sleepMin,
                errorMessage: goalsVM.fieldErrors["nightlySleepMinMinutes"]
            )

            divider

            stepperRow(
                label: "Max sleep",
                caption: "per night",
                value: $sleepMaxMinutes,
                range: 360...960,
                step: 30,
                unit: "min",
                field: "nightlySleepMaxMinutes",
                focus: .sleepMax,
                errorMessage: goalsVM.fieldErrors["nightlySleepMaxMinutes"]
            )
        }
    }

    private func groupedSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(AppColors.textTertiary)

                Spacer()
            }
            .padding(.leading, 2)

            VStack(spacing: 0) {
                content()
            }
            .appGlassSurface()
        }
    }

    private var divider: some View {
        Divider()
            .padding(.leading, AppSpacing.paddingHorizontal + 20)
            .opacity(0.3)
    }

    private static func roundNutrition(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }

    private func nutritionStepperRow(
        label: String,
        caption: String? = nil,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        unit: String,
        field: String,
        focus: Field,
        errorMessage: String?
    ) -> some View {
        let stepperValue = Binding(
            get: { value.wrappedValue },
            set: { newValue in
                value.wrappedValue = Self.roundNutrition(newValue)
                goalsVM.clearFieldError(field)
            }
        )

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Circle()
                    .fill(AppColors.accent.opacity(0.8))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)

                    if let caption {
                        Text(caption)
                            .font(.system(size: 10))
                            .foregroundStyle(AppColors.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 12)

                HStack(spacing: 4) {
                    TextField(
                        "",
                        value: stepperValue,
                        format: .number.grouping(.never).precision(.fractionLength(0...1))
                    )
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: focus)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textPrimary)
                    .tint(AppColors.accent)
                    .frame(width: 75)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(.rect(cornerRadius: 6))

                    Text(unit)
                        .font(.system(size: 11))
                        .foregroundStyle(AppColors.textSecondary)
                }

                Stepper("", value: stepperValue, in: range, step: step)
                    .labelsHidden()
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(AppColors.error)
            }
        }
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .padding(.vertical, 8)
    }

    private func stepperRow(
        label: String,
        caption: String? = nil,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        unit: String,
        field: String,
        focus: Field,
        errorMessage: String?
    ) -> some View {
        let stepperValue = Binding(
            get: { value.wrappedValue },
            set: { newValue in
                value.wrappedValue = newValue
                goalsVM.clearFieldError(field)
            }
        )

        // Название может быть в две строки через "\n" (Active\ncalories):
        // каждое слово — отдельная строка, чтобы узкая колонка
        // уменьшала шрифт, а не обрезала текст точками.
        let labelParts = label.components(separatedBy: "\n")

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Circle()
                    .fill(AppColors.accent.opacity(0.8))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 1) {
                    ForEach(labelParts, id: \.self) { part in
                        Text(part)
                            .font(.system(size: 13))
                            .foregroundStyle(AppColors.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }

                    if let caption {
                        Text(caption)
                            .font(.system(size: 10))
                            .foregroundStyle(AppColors.textTertiary)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 56, alignment: .leading)

                Spacer(minLength: 12)

                HStack(spacing: 4) {
                    TextField(
                        "",
                        value: stepperValue,
                        format: .number.grouping(.never)
                    )
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: focus)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textPrimary)
                    .tint(AppColors.accent)
                    .frame(width: 64)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(.rect(cornerRadius: 6))

                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 11))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                }

                Stepper("", value: stepperValue, in: range, step: step)
                    .labelsHidden()
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(AppColors.error)
            }
        }
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .padding(.vertical, 8)
    }

    private var saveButton: some View {
        VStack(spacing: 10) {
            if let saveError = goalsVM.saveError {
                ErrorView(error: saveError, onRetry: retryLastSaveAction)
            }

            Button {
                focusedField = nil

                Task { @MainActor in
                    await Task.yield()
                    await save()
                }
            } label: {
                if isSaving {
                    ProgressView()
                        .tint(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                } else {
                    Text(successMessage ?? "Save goals")
                        .font(.headline)
                        .foregroundColor(AppColors.accentOnPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
            }
            .background(
                successMessage != nil
                    ? AppColors.accent.opacity(0.7)
                    : AppColors.accent
            )
            .cornerRadius(AppRadius.medium)
            .disabled(isSaving)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Goal Activity")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColors.textPrimary)

                Text("Track how your daily targets change over time")
                    .font(.system(size: 11))
                    .foregroundStyle(AppColors.textTertiary)
            }

            if let historyError = goalsVM.historyError {
                ErrorView(error: historyError) {
                    Task {
                        await loadHistory(forceNetwork: true)
                    }
                }
            } else if history.isEmpty {
                emptyHistoryView
            } else {
                GoalHistoryTimeline(entries: history)
                loadMoreHistoryButton
            }
        }
    }

    private var emptyHistoryView: some View {
        VStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 24))
                .foregroundStyle(AppColors.textTertiary)

            Text("No goal changes yet")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppColors.textSecondary)

            Text("Your goal history will appear here after your first update.")
                .font(.system(size: 11))
                .foregroundStyle(AppColors.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .appGlassSurface()
    }

    @ViewBuilder
    private var loadMoreHistoryButton: some View {
        if historyNextCursor != nil {
            Button {
                Task {
                    await loadMoreHistory()
                }
            } label: {
                HStack(spacing: 6) {
                    if isLoadingMoreHistory {
                        ProgressView()
                            .tint(AppColors.accent)
                    } else {
                        Text("Load older changes")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColors.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .disabled(isLoadingMoreHistory)
        }
    }

    private func save() async {
        guard !isSaving else { return }

        isSaving = true
        defer { isSaving = false }

        let baseline = lastSeededDrafts ?? currentDraftSnapshot

        let success = await goalsVM.updateGoals(
            calories: changed(calories, baseline.calories),
            protein: changed(protein, baseline.protein),
            fat: changed(fat, baseline.fat),
            carbs: changed(carbs, baseline.carbs),
            water: changed(water, baseline.water),
            steps: changed(steps, baseline.steps),
            activeCalories: changed(activeCalories, baseline.activeCalories),
            workouts: changed(workouts, baseline.workouts),
            workoutMinutes: changed(workoutMinutes, baseline.workoutMinutes),
            sleepMinMinutes: changed(sleepMinMinutes, baseline.sleepMinMinutes),
            sleepMaxMinutes: changed(sleepMaxMinutes, baseline.sleepMaxMinutes)
        )

        if success {
            successMessage = "Goals saved"

            Task {
                await loadHistory(forceNetwork: true)
            }
        }
    }

    private var currentDraftSnapshot: GoalDraftSnapshot {
        GoalDraftSnapshot(
            calories: calories,
            protein: protein,
            fat: fat,
            carbs: carbs,
            water: water,
            steps: steps,
            activeCalories: activeCalories,
            workouts: workouts,
            workoutMinutes: workoutMinutes,
            sleepMinMinutes: sleepMinMinutes,
            sleepMaxMinutes: sleepMaxMinutes
        )
    }

    private func changed<T: Equatable>(_ draft: T, _ saved: T) -> T? {
        guard draft != saved else { return nil }
        return draft
    }

    @discardableResult
    private func clearOverride(for metric: GoalMetricKey) async -> Bool {
        let success = await goalsVM.clearManualOverride(metric: metric)

        guard success else { return false }

        seedDrafts()

        successMessage = "Automatic calculation enabled for \(GoalHistoryFormat.metricLabel(metric.rawValue))"

        await loadHistory(forceNetwork: true)

        return true
    }

    private func enterManualMode() {
        focusedField = nil

        Task {
            let success = await goalsVM.setManualMode()
            guard success else { return }

            seedDrafts()
            successMessage = "Manual mode enabled"

            await loadHistory(forceNetwork: true)
        }
    }

    private func returnToAutomatic() {
        focusedField = nil

        Task {
            let success = await goalsVM.resetGoalsToAutomatic()
            guard success else { return }

            seedDrafts()
            successMessage = "Automatic mode enabled"

            await loadHistory(forceNetwork: true)
        }
    }

    private func clearFixedFields() {
        focusedField = nil

        Task {
            let success = await goalsVM.clearManualOverrides()
            guard success else { return }

            seedDrafts()
            successMessage = "Fixed fields cleared"

            await loadHistory(forceNetwork: true)
        }
    }

    private func retryLastSaveAction() {
        focusedField = nil

        Task {
            await save()
        }
    }

    private func seedDrafts() {
        guard let goals = currentGoals, goals != lastSeededGoals else { return }

        lastSeededGoals = goals

        calories = goals.dailyCaloriesGoal ?? calories
        protein = goals.dailyProteinGoal ?? protein
        fat = goals.dailyFatGoal ?? fat
        carbs = goals.dailyCarbsGoal ?? carbs
        water = goals.dailyWaterGoal ?? water
        steps = goals.dailyStepsGoal ?? steps
        activeCalories = goals.dailyActiveCaloriesGoal ?? activeCalories
        workouts = goals.weeklyWorkoutsGoal ?? workouts
        workoutMinutes = goals.weeklyWorkoutMinutesGoal ?? workoutMinutes
        sleepMinMinutes = goals.nightlySleepMinMinutes ?? sleepMinMinutes
        sleepMaxMinutes = goals.nightlySleepMaxMinutes ?? sleepMaxMinutes

        lastSeededDrafts = currentDraftSnapshot
    }

    private func loadHistory(forceNetwork: Bool = false) async {
        guard let page = await goalsVM.loadGoalHistory(forceNetwork: forceNetwork) else {
            return
        }

        history = page.items
        historyNextCursor = page.nextCursor
    }

    private func loadMoreHistory() async {
        guard let cursor = historyNextCursor, !isLoadingMoreHistory else {
            return
        }

        isLoadingMoreHistory = true
        defer { isLoadingMoreHistory = false }

        guard let page = await goalsVM.loadGoalHistory(cursor: cursor) else {
            return
        }

        let known = Set(history.map(\.id))
        history.append(contentsOf: page.items.filter { !known.contains($0.id) })
        historyNextCursor = page.nextCursor
    }
}

#Preview("Goals Management") {
    let coordinator = AppCoordinator(container: AppDependencyContainer())
    let goalsVM = GoalsViewModel(
        coordinator: coordinator,
        service: MockGoalsService()
    )

    goalsVM.state = .loaded(
        UserGoals(
            id: "mock",
            userId: "mock",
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
            nightlySleepMaxMinutes: 500,
            source: "personalized",
            createdAt: nil,
            updatedAt: nil
        )
    )

    return NavigationStack {
        GoalsManagementView(
            goalsVM: goalsVM,
            onEditPlan: {}
        )
    }
    .background(AppColors.background)
}
