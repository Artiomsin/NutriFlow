import SwiftUI

struct ProgressDashboardView: View {
    @Environment(\.locale) private var locale

    @Bindable var analyticsVM: AnalyticsViewModel
    @Bindable var chartVM: ProgressChartViewModel
    @Bindable var goalsVM: GoalsViewModel
    @Bindable var goalsProgressVM: GoalsProgressViewModel
    @Bindable var periodState: PeriodState
    var tabBarState: TabBarState = TabBarState()

    let progressRefreshState: ProgressRefreshState
    let isActive: Bool

    @State private var prefsStore = PreferencesStore.shared
    @State private var hasLoadedProgress = false
    @State private var isInitialProgressLoading = false
    @State private var handledFullReloadRevision: UInt = 0
    @State private var handledGoalsRevision: UInt = 0
    @State private var progressRefreshTask: Task<Void, Never>?
    @State private var showWeightEntry = false
    @State private var weightInput = ""
    @State private var weightEntryDate = Date()
    @State private var weightEntryError: AppError?
    @State private var isRecordingWeight = false
    @State private var showWeightHistory = false
    @State private var pendingWeightDeletion: WeightLog?
    @State private var isDeletingWeight = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                header

                PeriodSelectorView(
                    selectedPeriod: periodState.type,
                    fromDate: periodState.fromDate,
                    toDate: periodState.toDate,
                    onPeriodChange: {
                        guard periodState.type != $0 else { return }
                        analyticsVM.setPeriod($0)
                        chartVM.setPeriod($0)
                    },
                    onCustomRange: { from, to in
                        guard periodState.type != .custom
                                || periodState.fromDate != from
                                || periodState.toDate != to else {
                            return
                        }
                        analyticsVM.setCustomRange(from: from, to: to)
                        chartVM.setCustomRange(from: from, to: to)
                    }
                )
                // Weight stays at the top of the dashboard. Changing a period
                // can alter the trend card's content, but it must not move the
                // card itself because other dashboard sections changed height.
                if periodState.type == .today {
                    todayWeightCard
                        .id("today-weight-card")
                        .transaction { $0.animation = nil }
                } else {
                    periodWeightCard
                        .id("period-weight-card")
                        .transaction { $0.animation = nil }
                }
                GoalsProgressCard(
                    viewModel: goalsProgressVM,
                    onApplyAdjustment: { days, metrics in
                        guard await goalsVM.applyProgressAdjustment(days: days, metrics: metrics) else {
                            return false
                        }
                        await goalsProgressVM.load(days: days, forceRefresh: true)
                        return true
                    },
                    onSnoozeAdjustment: { days in
                        guard await goalsVM.snoozeProgressAdjustment(days: 7) else {
                            return false
                        }
                        await goalsProgressVM.load(days: days, forceRefresh: true)
                        return true
                    }
                )
                analyticsContent
                chartsContent
                Spacer(minLength: 100)
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
        }
        .minimizeTabBarOnScroll(
            tabBarState: tabBarState
        )
        .refreshable {
            async let analytics: () = analyticsVM.refreshData()
            async let charts: () = chartVM.refreshData()
            async let goals: () = goalsVM.loadGoals()
            async let weight: () = chartVM.loadWeightSummary(forceRefresh: true)
            async let periodGoals: () = goalsVM.loadPeriodGoals(
                endingOn: periodState.toDate,
                forceRefresh: true
            )
            async let goalProgress: () = goalsProgressVM.load(forceRefresh: true)
            (_, _, _, _, _, _) = await (analytics, charts, goals, weight, periodGoals, goalProgress)
        }
        .onAppear {
            loadInitialIfNeeded()
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            if hasLoadedProgress {
                scheduleProgressRefreshIfNeeded()
            } else {
                loadInitialIfNeeded()
            }
        }
        .onChange(of: progressRefreshState.revision) { _, _ in
            scheduleProgressRefreshIfNeeded()
        }
        .task(id: periodGoalsKey) {
            await goalsVM.loadPeriodGoals(endingOn: periodState.toDate)
        }
        .sheet(isPresented: $chartVM.showDaySheet) {
            DayDetailSheet(
                dateStr: chartVM.selectedDateStr,
                food: chartVM.selectedDateFood,
                water: chartVM.selectedDateWater,
                goals: dayDetailGoals,
                goalVersions: chartVM.selectedDateGoalVersions,
                state: chartVM.dayDetailState,
                activity: chartVM.selectedDateActivity,
                workouts: chartVM.selectedDateWorkouts,
                warning: chartVM.dayDetailWarning,
                onRetry: { Task { await chartVM.loadDayDetail(date: chartVM.selectedDateStr) } }
            )
        }
        .sheet(isPresented: $showWeightEntry) {
            WeightEntrySheet(
                weightInput: $weightInput,
                entryDate: $weightEntryDate,
                error: $weightEntryError,
                isSaving: isRecordingWeight,
                latestWeightKg: chartVM.weightLatestKg,
                existingEntry: weightEntryForSelectedDate,
                comparisonWeightKg: comparisonWeightForSelectedDate,
                preferredUnits: prefsStore.preferredUnits,
                onSave: recordWeight
            )
        }
        .sheet(isPresented: $showWeightHistory) {
            weightHistorySheet
        }
    }

    /// The Settings screen and today's detail must reflect the same active
    /// goal immediately after `PATCH /goals` succeeds. A completed day keeps
    /// the version resolved by its date in `selectedDateGoals`.
    private var dayDetailGoals: UserGoals? {
        let today = AppDate.dateOnlyFormatter().string(from: Date())
        guard chartVM.selectedDateStr == today,
              case .loaded(let currentGoals) = goalsVM.state
        else {
            return chartVM.selectedDateGoals
        }
        return currentGoals
    }

    private var periodGoalsKey: String {
        "\(periodState.type.rawValue)-\(AppDate.dateOnlyFormatter().string(from: periodState.toDate))"
    }

    @MainActor
    private func scheduleProgressRefreshIfNeeded() {
        guard isActive, hasLoadedProgress else { return }

        let revision = progressRefreshState.revision
        let needsWeightReload =
            progressRefreshState.fullReloadRevision != handledFullReloadRevision
        let needsGoalsReload =
            progressRefreshState.goalsRevision != handledGoalsRevision
        handledFullReloadRevision = progressRefreshState.fullReloadRevision
        handledGoalsRevision = progressRefreshState.goalsRevision

        progressRefreshTask?.cancel()
        progressRefreshTask = Task {
            if needsGoalsReload {
                await goalsVM.invalidatePeriodGoalsCache()
            }

            async let analytics: () = analyticsVM.refreshIfNeeded(currentRevision: revision)
            async let charts: () = chartVM.refreshIfNeeded(
                currentRevision: revision,
                reloadWeight: needsWeightReload
            )
            async let currentGoals: () = goalsVM.loadGoals(forceRefresh: needsGoalsReload)
            async let periodGoals: () = goalsVM.loadPeriodGoals(endingOn: periodState.toDate)
            async let goalProgress: () = goalsProgressVM.load(forceRefresh: needsGoalsReload)
            (_, _, _, _, _) = await (analytics, charts, currentGoals, periodGoals, goalProgress)

            guard !Task.isCancelled,
                  chartVM.showDaySheet,
                  !chartVM.selectedDateStr.isEmpty
            else {
                return
            }
            await chartVM.loadDayDetail(date: chartVM.selectedDateStr)
        }
    }

    @MainActor
    private func loadInitialIfNeeded() {
        guard isActive, !hasLoadedProgress, !isInitialProgressLoading else {
            return
        }

        isInitialProgressLoading = true
        let revision = progressRefreshState.revision
        let fullReloadRevision = progressRefreshState.fullReloadRevision

        Task {
            defer {
                isInitialProgressLoading = false
            }

            async let analytics: () = analyticsVM.loadAnalytics()
            async let charts: () = chartVM.loadChartData()
            async let goals: () = goalsVM.loadGoals()
            async let periodGoals: () = goalsVM.loadPeriodGoals(endingOn: periodState.toDate)
            async let weight: () = chartVM.loadWeightSummary()
            async let goalProgress: () = goalsProgressVM.load()
            (_, _, _, _, _, _) = await (analytics, charts, goals, periodGoals, weight, goalProgress)
            handledFullReloadRevision = fullReloadRevision
            handledGoalsRevision = progressRefreshState.goalsRevision

            var analyticsLoaded = false
            var chartsLoaded = false

            switch analyticsVM.state {
            case .loaded, .empty:
                analyticsVM.markRevisionAsCurrent(revision)
                analyticsLoaded = true
            default:
                break
            }

            if case .loaded = chartVM.chartState {
                chartVM.markRevisionAsCurrent(revision)
                chartsLoaded = true
            }

            hasLoadedProgress = analyticsLoaded && chartsLoaded
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Progress")
                .font(AppTypography.heading1)
                .foregroundColor(AppColors.textPrimary)
                .padding(.top, AppSpacing.headerPaddingTop)
            Text("Your nutrition trends")
                .font(.footnote)
                .foregroundColor(AppColors.textSecondary)
        }
    }

    @ViewBuilder
    private var analyticsContent: some View {
        switch analyticsVM.state {
        case .idle:
            EmptyView()
        case .loading:
            ProgressAnalyticsSkeleton()
        case .loaded(let analytics):
            VStack(spacing: 20) {
                if periodState.type != .today {
                    AnalyticsHeroView(
                        streak: analytics.streak,
                        trend: analytics.trend
                    )
                }

                ringsGrid(analytics: analytics)

                if periodState.type != .today {
                    AnalyticsStatsView(
                        avgCalories: analytics.averageCalories,
                        avgProtein: analytics.averageProtein,
                        avgFat: analytics.averageFat,
                        avgCarbs: analytics.averageCarbs,
                        avgWater: analytics.averageWater,
                        daysTracked: analytics.daysTracked,
                        totalDays: analytics.totalDays
                    )
                }
            }
        case .empty:
            VStack(spacing: 20) {
                ringsGrid(analytics: zeroAnalytics)
                emptyState
            }
        case .error(let error):
            ErrorView(error: error) {
                Task { await analyticsVM.refreshData() }
            }
        }
    }

    private var zeroAnalytics: AnalyticsResponse {
        AnalyticsResponse.zero(
            period: periodState.type.rawValue,
            fromDate: AppDate.dateOnlyFormatter().string(from: periodState.fromDate),
            toDate: AppDate.dateOnlyFormatter().string(from: periodState.toDate)
        )
    }

    private var todayWeightCard: some View {
        TodayWeightCardView(
            latestKg: chartVM.weightLatestKg,
            goalsProgress: goalsProgressVM.progress,
            isLoading: chartVM.isWeightLoading,
            error: chartVM.weightError,
            onRetry: { Task { await chartVM.loadWeightSummary() } },
            onRecordWeight: presentWeightEntry,
            onManageWeights: presentWeightHistory
        )
    }

    private var periodWeightCard: some View {
        WeightCardView(
            points: chartVM.weightPoints,
            latestKg: chartVM.weightLatestKg,
            goalsProgress: goalsProgressVM.progress,
            deltaKg: chartVM.weightDeltaKg,
            weeklyRateKg: chartVM.weightWeeklyRateKg,
            periodLabel: chartVM.weightPeriodLabel,
            isLoading: chartVM.isWeightLoading,
            error: chartVM.weightError,
            isToday: false,
            onRetry: { Task { await chartVM.loadWeightSummary() } },
            onRecordWeight: presentWeightEntry,
            onManageWeights: presentWeightHistory
        )
    }

    private func presentWeightEntry() {
        weightInput = ""
        weightEntryDate = Date()
        weightEntryError = nil
        showWeightEntry = true
        Task { await chartVM.loadWeightHistory() }
    }

    private func presentWeightHistory() {
        chartVM.weightHistoryError = nil
        showWeightHistory = true
    }

    private func recordWeight() {
        guard let displayWeight = UnitConversion.parseDecimal(weightInput) else {
            weightEntryError = .validation(message: AppLocalization.string( "Enter a valid weight.", locale: locale))
            return
        }

        let weightKg = UnitConversion.bodyWeightToKg(
            displayWeight,
            preferred: prefsStore.preferredUnits
        )
        guard (20...400).contains(weightKg) else {
            weightEntryError = .validation(message: AppLocalization.string( "Enter a weight between 20 and 400 kg.", locale: locale))
            return
        }

        let calendar = AppDate.calendar
        guard calendar.startOfDay(for: weightEntryDate)
            <= calendar.startOfDay(for: .now) else {
            weightEntryError = .validation(message: "Choose today or a past date.")
            return
        }

        let entryDate = AppDate.dateOnlyFormatter().string(from: weightEntryDate)

        isRecordingWeight = true
        weightEntryError = nil
        Task {
            defer { isRecordingWeight = false }
            do {
                let updatesCurrentWeight = try await chartVM.recordWeight(weightKg, on: entryDate)
                async let goalProgress: () = goalsProgressVM.load(forceRefresh: true)
                if updatesCurrentWeight {
                    async let goals: () = goalsVM.loadGoals(forceRefresh: true)
                    (_, _) = await (goals, goalProgress)
                } else {
                    await goalProgress
                }
                showWeightEntry = false
            } catch {
                weightEntryError = ErrorMapper.map(error)
            }
        }
    }

    private var selectedWeightEntryDateString: String {
        AppDate.dateOnlyFormatter().string(from: weightEntryDate)
    }

    private var weightEntryForSelectedDate: WeightLog? {
        chartVM.weightEntries.first {
            String($0.entryDate.prefix(10)) == selectedWeightEntryDateString
        }
    }

    private var comparisonWeightForSelectedDate: Double? {
        chartVM.weightEntries
            .filter { String($0.entryDate.prefix(10)) < selectedWeightEntryDateString }
            .max { String($0.entryDate.prefix(10)) < String($1.entryDate.prefix(10)) }?
            .weightKg
    }

    private func weightRecordRow(_ entry: WeightLog) -> some View {
        let isInitial = entry.source == "initial"
        let tint = isInitial ? AppColors.success : AppColors.accent
        let weightText = UnitConversion.formatBodyWeight(
            kg: entry.weightKg,
            preferred: prefsStore.preferredUnits
        )
        let unitLabel = prefsStore.preferredUnits.weight == .imperial
            ? AppLocalization.string("lb", locale: locale)
            : AppLocalization.string( "kg", locale: locale)
        let dateText = formattedWeightDate(entry.entryDate)

        return HStack {
            Image(systemName: isInitial ? "flag.fill" : "scalemass.fill")
                .font(.footnote.weight(.semibold))
                .foregroundColor(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(dateText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)
                Text(isInitial ? "Initial weight" : "Manual record")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            }

            Spacer()

            Text("\(weightText) \(unitLabel)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(AppColors.textPrimary)

            if !isInitial {
                Button(role: .destructive) {
                    pendingWeightDeletion = entry
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(isDeletingWeight)
                .accessibilityLabel("Delete weight record")
            }
        }
    }

    private var weightHistorySheet: some View {
        NavigationStack {
            List {
                if let weightHistoryError = chartVM.weightHistoryError {
                    ErrorView(error: weightHistoryError) {
                        Task { await chartVM.loadWeightHistory() }
                    }
                }

                if chartVM.isWeightHistoryLoading && chartVM.weightEntries.isEmpty {
                    ForEach(0..<4, id: \.self) { _ in
                        weightHistorySkeletonRow
                    }
                } else if chartVM.weightEntries.isEmpty && chartVM.weightHistoryError == nil {
                    Text("No weight records yet.")
                        .font(.subheadline)
                        .foregroundColor(AppColors.textSecondary)
                } else {
                    ForEach(chartVM.weightEntries.reversed()) { entry in
                        weightRecordRow(entry)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppColors.background)
            .navigationTitle("Weight records")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showWeightHistory = false }
                }
            }
            .task {
                await chartVM.loadWeightHistory()
            }
            .confirmationDialog(
                "Delete this weight record?",
                isPresented: Binding(
                    get: { pendingWeightDeletion != nil },
                    set: { if !$0 { pendingWeightDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    deleteSelectedWeight()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("The chart and automatic goals will be updated if this is today’s current record.")
            }
        }
    }

    private var weightHistorySkeletonRow: some View {
        HStack(spacing: 12) {
            SkeletonBlock(width: 30, height: 30, cornerRadius: 15)

            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 96, height: 12)
                SkeletonBlock(width: 72, height: 10)
            }

            Spacer()

            SkeletonBlock(width: 64, height: 12)
        }
        .skeletonShimmer()
    }

    private func deleteSelectedWeight() {
        guard let entry = pendingWeightDeletion else { return }
        isDeletingWeight = true
        Task {
            defer {
                isDeletingWeight = false
                pendingWeightDeletion = nil
            }
            do {
                try await chartVM.deleteWeightEntry(date: entry.entryDate)
                async let analytics: () = analyticsVM.refreshData()
                async let goals: () = goalsVM.loadGoals()
                async let goalProgress: () = goalsProgressVM.load(forceRefresh: true)
                (_, _, _) = await (analytics, goals, goalProgress)
            } catch {
                chartVM.weightHistoryError = ErrorMapper.map(error)
            }
        }
    }

    private func formattedWeightDate(_ value: String) -> String {
        guard let date = AppDate.dateOnlyFormatter().date(from: String(value.prefix(10))) else {
            return value
        }
        return AppDate.displayFormatter("EEEE, MMM d", locale: locale).string(from: date)
    }

    /// Describes what one chart point represents. Derived from the same
    /// aggregation level the VM used to build the points, so the caption cannot
    /// claim an average for periods that render raw days.
    private var chartPointCaption: String {
        switch chartVM.chartAggregationLevel {
        case .day:
            return periodState.type == .today
                ? AppLocalization.string("Hourly intake", locale: locale)
                : AppLocalization.string("Daily intake", locale: locale)
        case .week, .month:
            return AppLocalization.string("Average per tracked day", locale: locale)
        }
    }

    @ViewBuilder
    private var chartsContent: some View {
        switch chartVM.chartState {
        case .idle, .loading:
            ProgressChartsSkeleton()
        case .loaded(let data):
            ZStack {
                if hasChartData(data) {
                    VStack(spacing: 20) {
                        if let firstCalories = data.first(where: { $0.calories > 0 }) {
                            CaloriesChartView(
                                data: data,
                                total: chartVM.totalCaloriesSum,
                                valueDescription: chartPointCaption,
                                canTap: chartVM.canTapBars,
                                onBarTap: { chartVM.handleBarTap(point: $0) },
                                initialScrollX: initialScrollLabel(in: data, firstDataPoint: firstCalories)
                            )
                        }

                        if let firstWater = data.first(where: { $0.waterMl > 0 }) {
                            WaterChartView(
                                data: data,
                                totalMl: chartVM.totalWaterSum,
                                valueDescription: chartPointCaption,
                                canTap: chartVM.canTapBars,
                                onBarTap: { chartVM.handleBarTap(point: $0) },
                                initialScrollX: initialScrollLabel(in: data, firstDataPoint: firstWater)
                            )
                        }

                        if let firstMacros = data.first(where: { $0.protein > 0 || $0.fat > 0 || $0.carbs > 0 }) {
                            NutritionChartView(
                                data: data,
                                protein: chartVM.avgProtein,
                                fat: chartVM.avgFat,
                                carbs: chartVM.avgCarbs,
                                title: periodState.type == .today ? "Macros (Today)" : "Macros (Avg / tracked day)",
                                canTap: chartVM.canTapBars,
                                onBarTap: { chartVM.handleBarTap(point: $0) },
                                initialScrollX: initialScrollLabel(in: data, firstDataPoint: firstMacros)
                            )
                        }

                        if let firstActivity = data.first(where: { $0.calories > 0 || $0.activeCalories > 0 || $0.basalCalories > 0 }) {
                            ActivityChartView(
                                data: data,
                                initialScrollX: initialScrollLabel(in: data, firstDataPoint: firstActivity)
                            )
                        }
                    }
                } else if case .empty = analyticsVM.state {
                    EmptyView()
                } else {
                    emptyState
                }
            }
            .overlay {
                if chartVM.isPeriodLoading {
                    RoundedRectangle(cornerRadius: AppRadius.medium)
                        .fill(AppColors.background.opacity(0.55))
                        .overlay {
                            ProgressView()
                                .tint(AppColors.accent)
                        }
                }
            }
            .allowsHitTesting(!chartVM.isPeriodLoading)
        case .error(let error):
            ErrorView(error: error) {
                Task { await chartVM.refreshData() }
            }
        }
    }

    private func hasChartData(_ data: [ChartDataPoint]) -> Bool {
        data.contains {
            $0.calories > 0 ||
            $0.waterMl > 0 ||
            $0.protein > 0 ||
            $0.fat > 0 ||
            $0.carbs > 0 ||
            $0.activeCalories > 0 ||
            $0.basalCalories > 0
        }
    }

    private func initialScrollLabel(in data: [ChartDataPoint], firstDataPoint: ChartDataPoint) -> String {
        firstDataPoint.label
    }

    private func ringsGrid(analytics: AnalyticsResponse) -> some View {
        func nutritionItem(
            icon: String,
            color: Color,
            title: LocalizedStringResource,
            pct: Int?
        ) -> ProgressRingItem {
            ProgressRingItem(
                icon: icon,
                color: color,
                title: title,
                pct: max(pct ?? 0, 0),
                source: "nutrition"
            )
        }

        let fitnessRows = goalsVM.fitnessGoalRows(
            avgSteps: Double(analytics.avgSteps ?? 0),
            avgActiveCalories: Double(analytics.avgActiveCalories ?? 0),
            sleepNightsInRange: analytics.sleepNightsInRange ?? 0,
            sleepTotalNights: analytics.sleepTotalNights ?? 0,
            workoutsDone: analytics.workoutsDone ?? 0,
            workoutMinutes: analytics.workoutMinutes ?? 0,
            daysCount: chartVM.periodDays
        )

        let primaryNutrition: [ProgressRingItem] = [
            nutritionItem(icon: "flame.fill", color: .orange, title: "Calories", pct: analytics.goalCaloriesPct),
            nutritionItem(icon: "drop.fill", color: .cyan, title: "Water", pct: analytics.goalWaterPct)
        ]

        let macroNutrients: [ProgressRingItem] = [
            nutritionItem(icon: "bolt.fill", color: .indigo, title: "Protein", pct: analytics.goalProteinPct),
            nutritionItem(icon: "drop.degreesign.fill", color: .green, title: "Fat", pct: analytics.goalFatPct),
            nutritionItem(icon: "leaf.arrow.circlepath", color: .purple, title: "Carbs", pct: analytics.goalCarbsPct)
        ]

        var dailyActivity: [ProgressRingItem] = []
        var trainingAndRecovery: [ProgressRingItem] = []
        for row in fitnessRows {
            let item = ProgressRingItem(
                icon: row.kind.icon,
                color: row.kind.color,
                title: row.kind.title,
                pct: row.percent,
                source: "fitness"
            )

            switch row.kind {
            case .steps, .activeCalories:
                dailyActivity.append(item)
            case .workouts, .workoutMinutes, .sleep:
                trainingAndRecovery.append(item)
            }
        }

        return ProgressRingSectionsView(
            primaryNutrition: primaryNutrition,
            macroNutrients: macroNutrients,
            dailyActivity: dailyActivity,
            trainingAndRecovery: trainingAndRecovery
        )
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(AppTypography.displayNumber)
                .foregroundColor(AppColors.textSecondary)
            Text("No data for this period")
                .font(.headline)
                .foregroundColor(AppColors.textSecondary)
            Text("Start tracking to see statistics")
                .font(.subheadline)
                .foregroundColor(AppColors.textTertiary )
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
    }
}

private struct WeightEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Binding var weightInput: String
    @Binding var entryDate: Date
    @Binding var error: AppError?

    let isSaving: Bool
    let latestWeightKg: Double?
    let existingEntry: WeightLog?
    let comparisonWeightKg: Double?
    let preferredUnits: PreferredUnits
    let onSave: () -> Void

    @FocusState private var isWeightFieldFocused: Bool

    private var unit: String {
        preferredUnits.weight == .imperial
            ? AppLocalization.string("lb", locale: locale)
            : AppLocalization.string( "kg", locale: locale)
    }

    private var lastWeightText: String? {
        guard let latestWeightKg else { return nil }
        let value = UnitConversion.formatBodyWeight(kg: latestWeightKg, preferred: preferredUnits)
        return "\(value) \(unit)"
    }

    private var selectedDateText: String {
        AppDate.displayFormatter("d MMM", locale: locale).string(from: entryDate)
    }

    private var isToday: Bool {
        AppDate.calendar.isDateInToday(entryDate)
    }

    private var buttonTitle: LocalizedStringKey {
        if isSaving { return "Saving…" }
        if existingEntry != nil { return "Update weight" }
        return "Save weight"
    }

    private var unusualChangeMessage: String? {
        guard let displayWeight = UnitConversion.parseDecimal(weightInput),
              let comparisonWeightKg else {
            return nil
        }
        let weightKg = UnitConversion.bodyWeightToKg(displayWeight, preferred: preferredUnits)
        let difference = abs(weightKg - comparisonWeightKg)
        guard difference >= 3 else { return nil }
        let text = UnitConversion.formatBodyWeight(kg: difference, preferred: preferredUnits)
        return AppLocalization.string( "A change of \(text) \(unit) since the previous record looks unusual. Please check the value.", locale: locale)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Record weight", systemImage: "scalemass.fill")
                        .font(.title3.weight(.bold))
                        .foregroundColor(AppColors.textPrimary)
                    Text(isToday
                         ? "Today’s record updates your current weight. Automatic goals may be recalculated."
                         : "A past record updates charts and your trend only. It does not change your current weight or goals.")
                        .font(.footnote)
                        .foregroundColor(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("WEIGHT")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppColors.textTertiary)

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("0", text: $weightInput)
                            .focused($isWeightFieldFocused)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.leading)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AppColors.textPrimary)
                            .tint(AppColors.accent)

                        Text(unit)
                            .font(.title3.weight(.semibold))
                            .foregroundColor(AppColors.textSecondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("DATE")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppColors.textTertiary)

                    DatePicker(
                        "Weight entry date",
                        selection: $entryDate,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                    .accessibilityLabel("Date of weight entry")
                }

                if existingEntry != nil {
                    Label("A record already exists for \(selectedDateText). Saving replaces it.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote)
                        .foregroundStyle(AppColors.accent)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let lastWeightText {
                    Label("Last recorded: \(lastWeightText)", systemImage: "clock.arrow.circlepath")
                        .font(.footnote)
                        .foregroundColor(AppColors.textSecondary)
                }

                if let unusualChangeMessage {
                    Label(unusualChangeMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppColors.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error {
                    ErrorView(error: error)
                }

                Spacer(minLength: 0)

                Button {
                    isWeightFieldFocused = false
                    onSave()
                } label: {
                    HStack(spacing: 8) {
                        if isSaving {
                            ProgressView().tint(AppColors.accentOnPrimary)
                        } else {
                            Image(systemName: "checkmark")
                        }
                        Text(buttonTitle)
                    }
                    .font(.headline)
                    .foregroundColor(AppColors.accentOnPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AppColors.accent)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                }
                .disabled(isSaving || weightInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(isSaving || weightInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
            }
            .padding(AppSpacing.paddingHorizontal)
            .dismissKeyboardOnTap(focus: $isWeightFieldFocused)
            .background(AppColors.background)
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isWeightFieldFocused = false
                        dismiss()
                    }
                }
            }
        }
        .onDisappear { isWeightFieldFocused = false }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

#Preview("Progress — Today") {
    ProgressPreviewContent(period: .today)
}

#Preview("Progress — Week") {
    ProgressPreviewContent(period: .week)
}

#Preview("Progress — Month") {
    ProgressPreviewContent(period: .month)
}

#Preview("Progress — Custom") {
    ProgressPreviewContent(period: .custom)
}

private struct ProgressPreviewContent: View {
    @State private var analyticsVM: AnalyticsViewModel
    @State private var chartVM: ProgressChartViewModel
    @State private var goalsVM: GoalsViewModel
    @State private var goalsProgressVM: GoalsProgressViewModel
    @State private var periodState: PeriodState
    private let progressRefreshState = ProgressRefreshState()

    init(period: PeriodType) {
        let data = Self.makePreviewData(period: period)
        _analyticsVM = State(initialValue: data.analytics)
        _chartVM = State(initialValue: data.chart)
        _goalsVM = State(initialValue: data.goals)
        _goalsProgressVM = State(initialValue: data.goalsProgress)
        _periodState = State(initialValue: data.period)
    }

    var body: some View {
        ProgressDashboardView(
                analyticsVM: analyticsVM,
                chartVM: chartVM,
                goalsVM: goalsVM,
                goalsProgressVM: goalsProgressVM,
                periodState: periodState,
                progressRefreshState: progressRefreshState,
                isActive: true
            )
            .background(AppColors.background)
    }

    private static func makePreviewData(period: PeriodType) -> (analytics: AnalyticsViewModel, chart: ProgressChartViewModel, goals: GoalsViewModel, goalsProgress: GoalsProgressViewModel, period: PeriodState) {
        let periodState = PeriodState()
        periodState.type = period
        if period == .custom {
            periodState.fromDate = AppDate.calendar.date(byAdding: .day, value: -13, to: Date()) ?? Date()
            periodState.toDate = Date()
        }
        let coordinator = AppCoordinator(container: AppDependencyContainer())
        let analyticsVM = AnalyticsViewModel(
            coordinator: coordinator,
            service: MockAnalyticsService(),
            periodState: periodState
        )
        let chartVM = ProgressChartViewModel(
            coordinator: coordinator,
            service: MockDailySummaryService(),
            periodState: periodState,
            foodService: MockFoodService(),
            waterService: MockWaterService(),
            goalsService: MockGoalsService(),
            activityService: MockActivityService(),
            profileService: MockProfileService(),
            workoutService: MockWorkoutService()
        )
        let goalsVM = GoalsViewModel(
            coordinator: coordinator,
            service: MockGoalsService()
        )
        let goalsProgressVM = GoalsProgressViewModel(
            coordinator: coordinator,
            service: MockGoalsService()
        )

        analyticsVM.state = .loaded(
            MockAnalyticsService.previewResponse(period: period.rawValue)
        )

        goalsVM.state = .loaded(UserGoals(
            id: "mock",
            userId: "mock",
            dailyCaloriesGoal: 2000,
            dailyProteinGoal: 120,
            dailyFatGoal: 70,
            dailyCarbsGoal: 220,
            dailyWaterGoal: 2000,
            dailyStepsGoal: 10000,
            dailyActiveCaloriesGoal: 500,
weeklyWorkoutsGoal: 5,
            weeklyWorkoutMinutesGoal: 150,
            nightlySleepMinMinutes: 360,
            nightlySleepMaxMinutes: 600,
            source: "mock",
            createdAt: nil,
            updatedAt: nil
        ))

        return (analyticsVM, chartVM, goalsVM, goalsProgressVM, periodState)
    }
}

extension FitnessGoalKind {
    var title: LocalizedStringResource {
        switch self {
        case .steps: return "Steps"
        case .activeCalories: return "Active kcal"
        case .sleep: return "Sleep"
        case .workouts: return "Workouts"
        case .workoutMinutes: return "Workout min"
        }
    }

    var icon: String {
        switch self {
        case .steps: return "figure.walk"
        case .activeCalories: return "flame.fill"
        case .sleep: return "moon.zzz.fill"
        case .workouts: return "dumbbell.fill"
        case .workoutMinutes: return "clock.fill"
        }
    }

    var color: Color {
        switch self {
        case .steps: return .blue
        case .activeCalories: return .pink
        case .sleep: return .teal
        case .workouts: return .green
        case .workoutMinutes: return .mint
        }
    }
}
