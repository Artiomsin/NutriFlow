import SwiftUI
import UIKit

struct MainTabView: View {
    let container: AppDependency
    let coordinator: AppCoordinator

    @State private var selectedTab = 0
    @State private var periodState: PeriodState
    @State private var tabBarState = TabBarState()
    @State private var progressRefreshState: ProgressRefreshState
    @State private var handledFullReloadRevision: UInt = 0
    @State private var showManualGoalsRecalculationPrompt = false

    @State private var homeVM: HomeViewModel
    @State private var analyticsVM: AnalyticsViewModel
    @State private var chartVM: ProgressChartViewModel
    @State private var progressGoalsVM: GoalsViewModel
    @State private var goalsProgressVM: GoalsProgressViewModel
    @State private var profileVM: ProfileViewModel

    init(container: AppDependency, coordinator: AppCoordinator) {
        self.init(container: container, coordinator: coordinator, previewHomeVM: nil)
    }

    init(container: AppDependency, coordinator: AppCoordinator, previewHomeVM: HomeViewModel?) {
        self.container = container
        self.coordinator = coordinator

        let period = PeriodState()
        let refreshState = ProgressRefreshState()
        self._periodState = State(initialValue: period)
        self._progressRefreshState = State(initialValue: refreshState)

        self._homeVM = State(initialValue: previewHomeVM ?? HomeFactory.make(
            coordinator: coordinator,
            container: container,
            progressRefreshState: refreshState
        ))

        let progress = ProgressFactory.make(
            coordinator: coordinator,
            container: container,
            periodState: period,
            progressRefreshState: refreshState
        )
        self._analyticsVM = State(initialValue: progress.0)
        self._chartVM = State(initialValue: progress.1)
        self._progressGoalsVM = State(initialValue: progress.2)
        self._goalsProgressVM = State(initialValue: progress.3)

        self._profileVM = State(
            initialValue: SettingsFactory.makeProfileViewModel(
                container: container,
                coordinator: coordinator,
                progressRefreshState: refreshState
            )
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AppColors.background.ignoresSafeArea()

            HomeView(homeViewModel: homeVM, foodService: container.foodService, coordinator: coordinator, tabBarState: tabBarState, analyticsTracker: container.analyticsTracker)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(selectedTab == 0 ? 1 : 0)
                .allowsHitTesting(selectedTab == 0)

            ProgressDashboardView(
                analyticsVM: analyticsVM,
                chartVM: chartVM,
                goalsVM: progressGoalsVM,
                goalsProgressVM: goalsProgressVM,
                periodState: periodState,
                tabBarState: tabBarState,
                progressRefreshState: progressRefreshState,
                isActive: selectedTab == 1
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(selectedTab == 1 ? 1 : 0)
            .allowsHitTesting(selectedTab == 1)

            SettingsView(
                viewModel: profileVM,
                goalsVM: progressGoalsVM,
                coordinator: coordinator,
                authService: container.authService,
                weightReminderScheduler: container.weightReminderScheduler,
                waterReminderScheduler: container.waterReminderScheduler,
                achievementNotificationService: container.achievementNotificationService,
                tabBarState: tabBarState,
                isActive: selectedTab == 2
            )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(selectedTab == 2 ? 1 : 0)
                .allowsHitTesting(selectedTab == 2)

            AnimatedTabBar(tabBarState: tabBarState, selectedTab: $selectedTab)
        }
        
        .ignoresSafeArea(.keyboard)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let bootstrapError = coordinator.bootstrapError {
                ErrorView(error: bootstrapError) {
                    Task {
                        await coordinator.retrySessionBootstrap()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        .confirmationDialog(
            "Recalculate your goals?",
            isPresented: $showManualGoalsRecalculationPrompt,
            titleVisibility: .visible
        ) {
            Button("Recalculate automatically") {
                clearManualGoalsPromptSnooze()
                resetGoalsToAutomatic()
            }

            Button("Keep manual goals") {
                snoozeManualGoalsPrompt()
                showManualGoalsRecalculationPrompt = false
            }
        } message: {
            Text(
                "Your profile or current weight changed. Your manual goals are unchanged. Recalculate them from your new data?"
            )
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.didBecomeActiveNotification
            )
        ) { _ in
            Task { await homeVM.handleBecameActive() }
            Task { await container.waterReminderScheduler.syncTodayReminder() }
        }
        .onChange(of: selectedTab) { _, newTab in
            tabBarState.isTabBarHidden = false
            tabBarState.isTabBarMinimized = false
            trackActiveTab(newTab)
            if newTab == 0 {
                Task { await homeVM.refreshGoalsIfNeeded() }
            }
        }
        .onChange(of: progressRefreshState.revision) { _, _ in
            // Weight, food, water, and goals mutations share this revision.
            // Keep Home's separate GoalsViewModel current even while Home is hidden.
            let needsFullReload =
                progressRefreshState.fullReloadRevision != handledFullReloadRevision
            handledFullReloadRevision = progressRefreshState.fullReloadRevision
            Task {
                if needsFullReload {
                    // A time zone change moves the boundaries of every day, so
                    // reload the summary, food, and water instead of only goals.
                    await homeVM.refreshAll()
                } else {
                    await homeVM.refreshGoalsIfNeeded()
                }
                await container.waterReminderScheduler.syncTodayReminder()
            }
        }
        .onChange(of: progressRefreshState.manualGoalsDecisionRevision) { _, revision in
            presentManualGoalsRecalculationPrompt(for: revision)
        }
        .onChange(of: coordinator.pendingNotificationType) { _, _ in
            openPendingNotificationDestination()
        }
        .onAppear {
            trackActiveTab(selectedTab)
            openPendingNotificationDestination()
        }
    }

    private let manualGoalsPromptSnoozeDays = 7
    private let manualGoalsPromptSnoozedUntilKey = "manual_goals_prompt_snoozed_until"
    private let manualGoalsPromptSnoozedGoalIdKey = "manual_goals_prompt_snoozed_goal_id"

    private func presentManualGoalsRecalculationPrompt(for revision: UInt) {
        Task {
            await progressGoalsVM.loadGoals(forceRefresh: true)

            guard revision == progressRefreshState.manualGoalsDecisionRevision,
                  case .loaded(let goals) = progressGoalsVM.state,
                  goals.mode == .manual
            else {
                return
            }

            let source = progressRefreshState.manualGoalsDecisionSource ?? .weightLog
            if shouldSuppressManualGoalsPrompt(for: goals, source: source) {
                return
            }

            showManualGoalsRecalculationPrompt = true
        }
    }

    private func shouldSuppressManualGoalsPrompt(for goals: UserGoals, source: ManualGoalsDecisionSource) -> Bool {
        // Profile changes are important; show immediately.
        guard source != .profileChange else { return false }

        guard
            let until = UserDefaults.standard.object(forKey: manualGoalsPromptSnoozedUntilKey) as? Date,
            until > Date()
        else {
            return false
        }

        let snoozedGoalId = UserDefaults.standard.string(forKey: manualGoalsPromptSnoozedGoalIdKey)
        // If manual mode was re-enabled (new goals version/id), show again.
        if let currentGoalId = goals.id, let snoozedGoalId, currentGoalId != snoozedGoalId {
            return false
        }

        return true
    }

    private func snoozeManualGoalsPrompt() {
        let until = Calendar.current.date(byAdding: .day, value: manualGoalsPromptSnoozeDays, to: Date()) ?? Date()
        UserDefaults.standard.set(until, forKey: manualGoalsPromptSnoozedUntilKey)
        if case .loaded(let goals) = progressGoalsVM.state {
            UserDefaults.standard.set(goals.id, forKey: manualGoalsPromptSnoozedGoalIdKey)
        }
    }

    private func clearManualGoalsPromptSnooze() {
        UserDefaults.standard.removeObject(forKey: manualGoalsPromptSnoozedUntilKey)
        UserDefaults.standard.removeObject(forKey: manualGoalsPromptSnoozedGoalIdKey)
    }

    private func resetGoalsToAutomatic() {
        Task {
            await progressGoalsVM.resetGoalsToAutomatic()
        }
    }

    private func openPendingNotificationDestination() {
        switch coordinator.consumePendingNotification() {
        case .weightReminder:
            selectedTab = 1
        case .waterReminder:
            selectedTab = 0
        case .achievement:
            analyticsVM.setPeriod(.today)
            chartVM.setPeriod(.today)
            selectedTab = 1
        default:
            break
        }
    }

    private func trackActiveTab(_ tab: Int) {
        TabScreen(rawValue: tab)?.trackOpen(container.analyticsTracker)
    }
}

private struct AnimatedTabBar: View {
    let tabBarState: TabBarState
    @Binding var selectedTab: Int

    var body: some View {
        CustomTabBar(selectedTab: $selectedTab)
            .padding(.horizontal, 20)
            .scaleEffect(tabBarState.isTabBarMinimized ? 0.85 : 1, anchor: .bottom)
            .opacity(tabBarState.isTabBarHidden ? 0 : (tabBarState.isTabBarMinimized ? 0.9 : 1))
            .offset(y: tabBarState.isTabBarHidden ? 120 : (tabBarState.isTabBarMinimized ? 8 : 0))
            .animation(.easeInOut(duration: 0.35), value: tabBarState.isTabBarHidden)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: tabBarState.isTabBarMinimized)
    }
}

#Preview("Main Tab") {
    let container = AppDependencyContainer()
    let coordinator = AppCoordinator(container: container)

    MainTabView(
        container: container,
        coordinator: coordinator,
        previewHomeVM: HomeFactory.makePreviewViewModel()
    )
    .environment(container.themeStore)
    .environment(\.glassEffectsMode, .subtle)
}
