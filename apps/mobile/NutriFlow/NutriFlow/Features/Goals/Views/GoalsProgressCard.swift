import SwiftUI

/// Explains whether the current weight trend is moving toward the active goal.
/// The API remains the source of truth for the status and any adjustment.
struct GoalsProgressCard: View {
    @Bindable var viewModel: GoalsProgressViewModel
    let onApplyAdjustment: (Int, GoalMetrics?) async -> Bool
    let onSnoozeAdjustment: ((Int) async -> Bool)?

    @State private var showAdjustmentConfirmation = false
    @State private var isApplyingAdjustment = false
    @State private var isSnoozingAdjustment = false
    @State private var preferencesStore = PreferencesStore.shared

    init(
        viewModel: GoalsProgressViewModel,
        onApplyAdjustment: @escaping (Int, GoalMetrics?) async -> Bool,
        onSnoozeAdjustment: ((Int) async -> Bool)? = nil
    ) {
        self.viewModel = viewModel
        self.onApplyAdjustment = onApplyAdjustment
        self.onSnoozeAdjustment = onSnoozeAdjustment
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            periodPicker

            if viewModel.isLoading && viewModel.progress == nil {
                loadingState
            } else if let error = viewModel.error, viewModel.progress == nil {
                ErrorView(error: error, onRetry: viewModel.retry)
            } else if let progress = viewModel.progress {
                progressContent(progress)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appGlassSurface()
        .task {
            guard viewModel.progress == nil else { return }
            await viewModel.load()
        }
        .onChange(of: viewModel.selectedDays) { _, _ in
            Task { await viewModel.load() }
        }
        .confirmationDialog(
            "Apply progress adjustment?",
            isPresented: $showAdjustmentConfirmation,
            titleVisibility: .visible
        ) {
            Button("Apply adjustment") {
                applyAdjustment()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This updates only the targets in the recommendation. You can review or change them later in Goals.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "figure.run.circle.fill")
                .font(.title3)
                .foregroundStyle(AppColors.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text("Goal progress")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)
                Text("Your weight trend and plan")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer()
        }
    }

    private var periodPicker: some View {
        Picker("Progress period", selection: $viewModel.selectedDays) {
            Text("7 days").tag(7)
            Text("14 days").tag(14)
            Text("30 days").tag(30)
        }
        .pickerStyle(.segmented)
        .accessibilityHint("Changes the period used to calculate your weight trend.")
    }

    private var loadingState: some View {
        VStack(alignment: .leading, spacing: 10) {
            SkeletonBlock(width: 150, height: 18)
            SkeletonBlock(width: 220, height: 13)
            SkeletonBlock(height: 64, cornerRadius: AppRadius.small)
        }
        .skeletonShimmer()
    }

    @ViewBuilder
    private func progressContent(_ progress: GoalsProgress) -> some View {
        statusRow(for: progress)

        if progress.status == "insufficient_data" {
            insufficientDataContent(progress)
        } else {
            paceComparison(progress)
            completionDates(progress)
            adherence(progress.metrics)
        }

        achievement(progress.achievement)
        recommendation(progress)
    }

    private func statusRow(for progress: GoalsProgress) -> some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon(progress.status))
                .foregroundStyle(statusColor(progress.status))
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(statusColor(progress.status).opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle(progress.status))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(statusDescription(progress))
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func insufficientDataContent(_ progress: GoalsProgress) -> some View {
        let count = progress.metrics?.weighInsCount ?? 0
        return Text("Add at least \(max(0, 3 - count)) more weight record\(count == 2 ? "" : "s") to calculate a reliable trend. Nutrition tracking also helps explain changes.")
            .font(.footnote)
            .foregroundStyle(AppColors.textSecondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
    }

    private func paceComparison(_ progress: GoalsProgress) -> some View {
        HStack(spacing: 12) {
            paceMetric(
                title: "Your pace",
                value: rateText(progress.metrics?.actualRateKgPerWeek)
            )
            Divider().frame(height: 38)
            paceMetric(
                title: "Plan pace",
                value: rateText(progress.metrics?.targetRateKgPerWeek)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paceMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func completionDates(_ progress: GoalsProgress) -> some View {
        if let completion = progress.estimatedCompletion {
            VStack(alignment: .leading, spacing: 7) {
                if let planned = dateText(completion.plannedDate) {
                    detailRow(title: "Plan estimate", value: planned)
                }
                if let trend = dateText(completion.byTrendDate) {
                    detailRow(title: "At your current pace", value: trend)
                }
                if let target = dateText(progress.goal?.targetDate) {
                    detailRow(title: "Your target date", value: target)
                }
            }
            .padding(12)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
        }
    }

    @ViewBuilder
    private func adherence(_ metrics: GoalsProgressMetrics?) -> some View {
        if let metrics {
            let items: [(String, Double?)] = [
                ("Calories", metrics.calorieAdherence),
                ("Protein", metrics.proteinAdherence),
                ("Fat", metrics.fatAdherence),
                ("Carbs", metrics.carbsAdherence),
            ]
            let visible = items.compactMap { title, value -> (String, Double)? in
                guard let value else { return nil }
                return (title, value)
            }
            if !visible.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(visible, id: \.0) { title, value in
                        adherenceMetric(title: title, value: value)
                    }
                }
            }
        }
    }

    private func adherenceMetric(title: String, value: Double) -> some View {
        let percent = Int((value * 100).rounded())
        return VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
            Text("\(percent)% on target")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func achievement(_ achievement: GoalsProgressAchievement?) -> some View {
        if let achievement {
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    achievement.achieved ? "Goal reached" : "Goal status",
                    systemImage: achievement.achieved ? "checkmark.seal.fill" : "target"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(achievement.achieved ? AppColors.success : AppColors.textPrimary)

                Text(achievement.message)
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let trendWeightKg = achievement.trendWeightKg {
                    detailRow(
                        title: "Trend weight",
                        value: bodyWeightText(trendWeightKg)
                    )
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (achievement.achieved ? AppColors.success : AppColors.surfaceSecondary)
                    .opacity(achievement.achieved ? 0.12 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
        }
    }

    @ViewBuilder
    private func recommendation(_ progress: GoalsProgress) -> some View {
        if let recommendation = progress.recommendation {
            VStack(alignment: .leading, spacing: 10) {
                if let text = recommendation.text, !text.isEmpty {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let macroWarning = recommendation.macroWarningText, !macroWarning.isEmpty {
                    Label(macroWarning, systemImage: "chart.bar.doc.horizontal")
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let adjustment = recommendation.suggestedAdjustment {
                    if recommendation.canApplyAdjustment {
                        adjustmentDetails(
                            adjustment,
                            currentTargetDate: progress.goal?.targetDate
                        )
                    } else {
                        blockedAdjustmentNotice(recommendation)
                    }
                } else if let blocked = blockedReasonText(recommendation) {
                    Label(blocked, systemImage: "clock.badge.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if recommendation.canApplyAdjustment,
                   recommendation.suggestedAdjustment != nil {
                    Button {
                        showAdjustmentConfirmation = true
                    } label: {
                        if isApplyingAdjustment {
                            ProgressView()
                                .tint(AppColors.accentOnPrimary)
                                .frame(maxWidth: .infinity)
                        } else {
                            Label("Apply quick adjustment", systemImage: "slider.horizontal.3")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppColors.accent)
                    .disabled(isApplyingAdjustment || isSnoozingAdjustment)

                    if let onSnoozeAdjustment {
                        Button {
                            Task {
                                guard !isSnoozingAdjustment else { return }
                                isSnoozingAdjustment = true
                                defer { isSnoozingAdjustment = false }
                                let ok = await onSnoozeAdjustment(viewModel.selectedDays)
                                if ok {
                                    await viewModel.load(forceRefresh: true)
                                }
                            }
                        } label: {
                            if isSnoozingAdjustment {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("Not now")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isApplyingAdjustment || isSnoozingAdjustment)
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder
    private func blockedAdjustmentNotice(_ recommendation: GoalsProgressRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reason = blockedReasonText(recommendation) {
                Label(reason, systemImage: "clock.badge.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let next = nextAvailableDateText(recommendation.nextAvailableAt) {
                detailRow(title: "Next check", value: next)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
    }

    private func blockedReasonText(_ recommendation: GoalsProgressRecommendation) -> String? {
        switch recommendation.microBlockReason {
        case "pending_personalization":
            return "A plan review is waiting in Goals. Review or dismiss it first, then a quick adjustment can be applied."
        case "snoozed":
            return "You snoozed this suggestion. Keep following the current plan for now."
        case "cooldown":
            return "A recent quick adjustment is still settling. Give it a few days before the next change."
        case "frequency_cap":
            return "You've had several quick adjustments recently. Keep the current plan stable for a bit."
        case "protein_low_guard":
            return nil
        case "insufficient_data":
            return "Not enough recent data yet. Log meals and weigh-ins so we can check your trend."
        case "no_adjustment", "none":
            return nil
        default:
            if recommendation.personalizationPending == true {
                return "A plan review is waiting in Goals. Review or dismiss it first."
            }
            if recommendation.nextAvailableAt != nil && recommendation.suggestedAdjustment != nil {
                return "A quick adjustment isn't available yet. Keep the current plan for now."
            }
            return nil
        }
    }

    private func nextAvailableDateText(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        guard let date = withFraction.date(from: iso) ?? plain.date(from: iso) else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func adjustmentDetails(
        _ adjustment: GoalProgressAdjustment,
        currentTargetDate: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let note = adjustment.note, !note.isEmpty {
                Label(note, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let previousRate = adjustment.basis?.previousWeeklyRateKg,
               let nextRate = adjustment.basis?.newWeeklyRateKg {
                detailRow(
                    title: "Pace",
                    value: "\(rateText(previousRate)) → \(rateText(nextRate))"
                )
            }

            if let suggestedDate = adjustment.suggestedPlan?.targetDate {
                detailRow(
                    title: "Target date",
                    value: targetDateChangeText(
                        from: currentTargetDate,
                        to: suggestedDate
                    )
                )
            }

            if !adjustment.diff.isEmpty {
                Text("Suggested changes")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)

                ForEach(adjustment.diff) { change in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(GoalHistoryFormat.metricLabel(change.metric))
                            .font(.footnote)
                            .foregroundStyle(AppColors.textPrimary)
                        Spacer(minLength: 8)
                        Text("\(goalMetricText(change.metric, change.from)) → \(goalMetricText(change.metric, change.to))")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(AppColors.textSecondary)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.footnote)
                .foregroundStyle(AppColors.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
        }
    }

    private func applyAdjustment() {
        guard let metrics = viewModel.progress?.recommendation?.suggestedAdjustment?.metrics else { return }
        isApplyingAdjustment = true
        Task {
            defer { isApplyingAdjustment = false }
            guard await onApplyAdjustment(viewModel.selectedDays, metrics) else { return }
        }
    }

    private func rateText(_ kgPerWeek: Double?) -> String {
        guard let kgPerWeek else { return "—" }
        let converted = UnitConversion.bodyWeightToDisplay(kg: kgPerWeek, preferred: preferencesStore.preferredUnits)
        let sign = converted > 0 ? "+" : converted < 0 ? "−" : ""
        let value = abs(converted).formatted(.number.precision(.fractionLength(0...2)))
        return "\(sign)\(value) \(UnitConversion.bodyWeightUnitLabel(preferred: preferencesStore.preferredUnits))/week"
    }

    private func bodyWeightText(_ kilograms: Double) -> String {
        let value = UnitConversion.formatBodyWeight(
            kg: kilograms,
            preferred: preferencesStore.preferredUnits
        )
        return "\(value) \(UnitConversion.bodyWeightUnitLabel(preferred: preferencesStore.preferredUnits))"
    }

    private func goalMetricText(_ metric: String, _ value: Double?) -> String {
        GoalHistoryFormat.value(
            metric,
            value,
            preferredUnits: preferencesStore.preferredUnits
        )
    }

    private func dateText(_ value: String?) -> String? {
        guard let value,
              let date = AppDate.dateOnlyFormatter().date(from: String(value.prefix(10))) else {
            return nil
        }
        return AppDate.displayFormatter("MMM d, yyyy").string(from: date)
    }

    private func targetDateChangeText(from current: String?, to suggested: String?) -> String {
        let before = dateText(current) ?? "—"
        let after = dateText(suggested) ?? suggested ?? "—"
        return "\(before) → \(after)"
    }

    private func statusTitle(_ status: String?) -> String {
        switch status {
        case "on_track": "On track"
        case "slightly_off": "A little off pace"
        case "off_track": "Your plan needs attention"
        default: "More data needed"
        }
    }

    private func statusDescription(_ progress: GoalsProgress) -> String {
        switch progress.status {
        case "on_track": "Your recent weight trend is close to the plan."
        case "slightly_off": "Your weight is moving, but not quite at the planned pace."
        case "off_track": "Your recent trend differs enough from the plan to review it."
        default: "We need more weight and nutrition records before estimating your trend."
        }
    }

    private func statusIcon(_ status: String?) -> String {
        switch status {
        case "on_track": "checkmark.circle.fill"
        case "slightly_off": "exclamationmark.circle.fill"
        case "off_track": "exclamationmark.triangle.fill"
        default: "chart.line.uptrend.xyaxis.circle"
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

#Preview("Goal progress") {
    let coordinator = AppCoordinator(container: AppDependencyContainer())
    let viewModel = GoalsProgressViewModel(coordinator: coordinator, service: MockGoalsService())
    viewModel.progress = GoalsProgress(
        period: ProgressPeriod(start: "2026-11-14", end: "2026-11-28", days: 14, timeZone: "Europe/Minsk"),
        status: "slightly_off",
        reason: "rate",
        direction: "lose",
        confidence: "medium",
        metrics: GoalsProgressMetrics(
            actualRateKgPerWeek: -0.3,
            targetRateKgPerWeek: -0.5,
            targetRateSource: "explicit",
            rateDeltaKgPerWeek: 0.2,
            weighInsCount: 4,
            loggedDaysCount: 10,
            activityDaysCount: 8,
            workoutDaysCount: 3,
            sleepNightsCount: 9,
            calorieAdherence: 0.82,
            proteinAdherence: 0.76,
            avgCalories: 1750,
            avgProtein: 112,
            calorieTarget: 1700,
            proteinTarget: 120
        ),
        recommendation: GoalsProgressRecommendation(
            action: "adjust_plan",
            text: "Последний темп ниже запланированного. Проверьте предложенную корректировку перед применением.",
            nothingToChange: false,
            suggestedAdjustment: GoalProgressAdjustment(
                metrics: GoalMetrics(
                    dailyCaloriesGoal: 1650,
                    dailyProteinGoal: nil,
                    dailyFatGoal: nil,
                    dailyCarbsGoal: nil,
                    dailyWaterGoal: nil,
                    dailyStepsGoal: nil,
                    dailyActiveCaloriesGoal: nil,
                    weeklyWorkoutsGoal: nil,
                    weeklyWorkoutMinutesGoal: nil,
                    nightlySleepMinMinutes: nil,
                    nightlySleepMaxMinutes: nil
                ),
                diff: [
                    GoalMetricChange(metric: "dailyCaloriesGoal", from: 1700, to: 1650)
                ],
                note: "Изменение ограничено безопасными пределами."
            )
        ),
        achievement: GoalsProgressAchievement(
            achieved: false,
            status: "not_achieved",
            message: "Цель по тренду ещё не достигнута.",
            trendWeightKg: 68.4,
            targetWeightKg: 60,
            targetWeightMinKg: nil,
            targetWeightMaxKg: nil,
            remainingKg: -8.4,
            inRange: nil,
            stableInRange: nil
        ),
        progressToTarget: GoalsProgressToTarget(
            mode: nil,
            targetWeightKg: 60,
            targetWeightMinKg: nil,
            targetWeightMaxKg: nil,
            currentTrendWeightKg: 68.4,
            remainingKg: -8.4,
            deltaKg: nil,
            distanceToRangeKg: nil,
            inRange: nil,
            belowRange: nil,
            aboveRange: nil,
            toleranceKg: nil
        ),
        estimatedCompletion: GoalEstimatedCompletion(
            plannedDate: "2027-03-01",
            byTrendDate: "2027-03-23",
            remainingKg: -8,
            targetRateKgPerWeek: -0.5,
            actualRateKgPerWeek: -0.3,
            isApproximate: true
        ),
        appliedGoals: nil,
        goal: GoalsProgressGoal(
            type: .lose,
            targetWeightKg: 60,
            weeklyRateKg: 0.5,
            targetDate: "2027-03-01",
            goalStartedAt: "2026-11-01",
            mode: .auto
        )
    )
    return GoalsProgressCard(viewModel: viewModel) { _, _ in true }
        .padding()
        .background(AppColors.background)
}
