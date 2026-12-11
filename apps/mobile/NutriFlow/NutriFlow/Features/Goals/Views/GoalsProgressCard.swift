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
    @State private var actionError: String?
    @State private var preferencesStore = PreferencesStore.shared
    @Environment(\.locale) private var locale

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
        .appCardSurface()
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
                if let goals = viewModel.progress?.goal {
                    Text(goals.mode == .manual ? "Manual mode" : "Automatic mode")
                        .font(.caption2)
                        .foregroundStyle(goals.mode == .manual ? AppColors.error : AppColors.success)
                }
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

    private func paceMetric(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
                .textCase(.uppercase)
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
            let items: [(LocalizedStringResource, Double?)] = [
                ("Calories", metrics.calorieAdherence),
                ("Protein", metrics.proteinAdherence),
                ("Fat", metrics.fatAdherence),
                ("Carbs", metrics.carbsAdherence),
            ]
            let visible = items.compactMap { title, value -> (LocalizedStringResource, Double)? in
                guard let value else { return nil }
                return (title, value)
            }
            if !visible.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(Array(visible.enumerated()), id: \.offset) { _, item in
                        adherenceMetric(title: item.0, value: item.1)
                    }
                }
            }
        }
    }

    private func adherenceMetric(title: LocalizedStringResource, value: Double) -> some View {
        let percent = Int((value * 100).rounded())
        let formattedPercent = (Double(percent) / 100).formatted(
            .percent
                .precision(.fractionLength(0))
                .locale(locale)
        )
        return VStack(alignment: .leading, spacing: 3) {
            Text(title).textCase(.uppercase)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
            Text("\(formattedPercent) on target")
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

                Text(AppLocalization.serverText(achievement.message, locale: locale))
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
                    Text(AppLocalization.serverText(text, locale: locale))
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let macroWarningText = macroWarningDisplayText(recommendation), !macroWarningText.isEmpty {
                    Label(macroWarningText, systemImage: "chart.bar.doc.horizontal")
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let microAdjustment = viewModel.progress?.microAdjustment
                if let microAdjustment {
                    if recommendation.canApplyAdjustment {
                        adjustmentDetails(
                            microAdjustment,
                            currentTargetDate: progress.goal?.targetDate
                        )
                    } else {
                        blockedAdjustmentNotice(recommendation)
                    }
                } else if recommendation.personalizationPending != true,
                          let blocked = blockedReasonText(recommendation) {
                    Label { Text(LocalizedStringKey(blocked)) } icon: { Image(systemName: "clock.badge.exclamationmark") }
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let actionError {
                    Text(LocalizedStringKey(actionError))
                        .font(.footnote)
                        .foregroundStyle(AppColors.error)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if recommendation.canApplyAdjustment, microAdjustment != nil {
                    Button {
                        actionError = nil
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
                                actionError = nil
                                defer { isSnoozingAdjustment = false }
                                let ok = await onSnoozeAdjustment(viewModel.selectedDays)
                                if ok {
                                    await viewModel.load(forceRefresh: true)
                                } else {
                                    actionError = "Couldn't snooze adjustment. Please try again."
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
                Label { Text(LocalizedStringKey(reason)) } icon: { Image(systemName: "clock.badge.exclamationmark") }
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
            if recommendation.nextAvailableAt != nil && viewModel.progress?.microAdjustment != nil {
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
        return date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        )
    }

    private func adjustmentDetails(
        _ adjustment: GoalProgressAdjustment,
        currentTargetDate: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let note = adjustment.note, !note.isEmpty {
                Label(AppLocalization.serverText(note, locale: locale), systemImage: "info.circle")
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

    private func detailRow(title: LocalizedStringKey, value: String) -> some View {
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
        guard let metrics = viewModel.progress?.microAdjustment?.metrics else { return }
        isApplyingAdjustment = true
        actionError = nil
        Task {
            defer { isApplyingAdjustment = false }
            let ok = await onApplyAdjustment(viewModel.selectedDays, metrics)
            if ok {
                await viewModel.load(forceRefresh: true)
            } else {
                actionError = "Couldn't apply adjustment. Refreshing recommendation..."
                await viewModel.load(forceRefresh: true)
            }
        }
    }

    private func rateText(_ kgPerWeek: Double?) -> String {
        guard let kgPerWeek else { return "—" }
        return UnitConversion.formatWeeklyRate(
            kgPerWeek: kgPerWeek,
            preferred: preferencesStore.preferredUnits,
            locale: locale,
            signed: true
        )
    }

    /// Composes the macro warning from server codes so it localizes even
    /// when the API predates localized progress text.
    private func macroWarningDisplayText(_ recommendation: GoalsProgressRecommendation) -> String? {
        if let warnings = recommendation.macroWarnings, !warnings.isEmpty {
            let names = warnings.map { warning in
                AppLocalization.serverText(
                    warning == "protein_low" ? "Protein" : warning == "fat_low" ? "Fat" : "Carbs",
                    locale: locale
                )
            }
            return AppLocalization.string(
                "Macro consistency is low (\(names.joined(separator: ", "))). Focus on macro balance; calorie adjustment remains the primary signal.",
                locale: locale
            )
        }
        guard let text = recommendation.macroWarningText, !text.isEmpty else { return nil }
        return AppLocalization.serverText(text, locale: locale)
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
            preferredUnits: preferencesStore.preferredUnits,
            locale: locale
        )
    }

    private func dateText(_ value: String?) -> String? {
        guard let value,
              let date = AppDate.dateOnlyFormatter().date(from: String(value.prefix(10))) else {
            return nil
        }
        return AppDate.displayFormatter("MMM d, yyyy", locale: locale).string(from: date)
    }

    private func targetDateChangeText(from current: String?, to suggested: String?) -> String {
        let before = dateText(current) ?? "—"
        let after = dateText(suggested) ?? suggested ?? "—"
        return "\(before) → \(after)"
    }

    private func statusTitle(_ status: String?) -> String {
        switch status {
        case "on_track": AppLocalization.string( "On track", locale: locale)
        case "slightly_off": AppLocalization.string( "A little off pace", locale: locale)
        case "off_track": AppLocalization.string( "Your plan needs attention", locale: locale)
        default: AppLocalization.string( "More data needed", locale: locale)
        }
    }

    private func statusDescription(_ progress: GoalsProgress) -> String {
        switch progress.status {
        case "on_track": AppLocalization.string( "Your recent weight trend is close to the plan.", locale: locale)
        case "slightly_off": AppLocalization.string( "Your weight is moving, but not quite at the planned pace.", locale: locale)
        case "off_track": AppLocalization.string( "Your recent trend differs enough from the plan to review it.", locale: locale)
        default: AppLocalization.string( "We need more weight and nutrition records before estimating your trend.", locale: locale)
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

