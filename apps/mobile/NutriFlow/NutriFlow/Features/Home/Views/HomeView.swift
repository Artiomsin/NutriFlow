import SwiftUI

enum HomeNavRoute: Hashable {
    case addFood
    case foodSearch
    case servingPicker(CatalogFood, Double?, String?)
    case addWater
    case scanFood
    case scanBarcode
    case scanResult([ScanAnalysisItem], Data?)
    case workoutHistory
    case sleepHistory
    case goals
}

struct HomeView: View {
    
    @Bindable var homeViewModel: HomeViewModel
    let foodService: FoodServiceProtocol
    let coordinator: AppCoordinator?
    let tabBarState: TabBarState
    let analyticsTracker: AnalyticsTracking?

    /// Backed by the coordinator so the stack survives the root subtree
    /// recreation on in-app language change (see AppCoordinator).
    private var navPath: Binding<[HomeNavRoute]> {
        Binding(
            get: { coordinator?.homePath ?? [] },
            set: { coordinator?.homePath = $0 }
        )
    }
    @State private var editingFood: FoodEntry?
    @State private var foodSearchVM: FoodSearchViewModel?
    @State private var hasLoaded = false
    @State private var categoryManagerVM: AddFoodViewModel?
    
    
    init(homeViewModel: HomeViewModel, foodService: FoodServiceProtocol, coordinator: AppCoordinator? = nil, tabBarState: TabBarState = TabBarState(), analyticsTracker: AnalyticsTracking? = nil) {
        self.homeViewModel = homeViewModel
        self.foodService = foodService
        self.coordinator = coordinator
        self.tabBarState = tabBarState
        self.analyticsTracker = analyticsTracker
    }
    
    var body: some View {
        NavigationStack(path: navPath) {
            content
                .sheet(item: $categoryManagerVM) { viewModel in
                    FoodManagementView(viewModel: viewModel)
                }
                .navigationDestination(for: HomeNavRoute.self) { route in
                    let _ = print("[Nav] destination -> \(route)")
                    switch route {
                    case .addFood:
                        let addFoodVM = AddFoodViewModel(service: foodService, coordinator: coordinator, analyticsTracker: analyticsTracker, todayFoodVM: homeViewModel.todayFoodVM)
                        AddFoodView(onSave: popToRoot, viewModel: addFoodVM, onSearchCatalog: {
                            navPath.wrappedValue.append(HomeNavRoute.foodSearch)
                        }, onSelectPopular: { food in
                            navPath.wrappedValue.append(HomeNavRoute.servingPicker(food, nil, nil))
                        },onScanBarcode: {
                            navPath.wrappedValue.append(HomeNavRoute.scanBarcode)
                        }, onScan: {
                            navPath.wrappedValue.append(.scanFood)
                        })
                    case .foodSearch:
                        searchView
                            .task {
                                if foodSearchVM == nil {
                                    foodSearchVM = FoodSearchViewModel(service: foodService, analyticsTracker: analyticsTracker)
                                }
                            }
                        
                    case .servingPicker(let food, let suggestedGrams, let suggestedUnit):
                        let pickerVM = ServingPickerViewModel(food: food, service: foodService, todayFoodVM: homeViewModel.todayFoodVM, suggestedGrams: suggestedGrams, suggestedUnit: suggestedUnit, coordinator: coordinator, analyticsTracker: analyticsTracker)
                        ServingPickerView(viewModel: pickerVM, onSave: popToRoot)
                    case .addWater:
                        AddWaterView(
                            waterViewModel: homeViewModel.waterVM,
                            onSave: { Task { await homeViewModel.loadDashboardSummary(forceRefresh: true) } }
                        )
                    case .scanFood:
                        ScanFoodView(service: foodService, analyticsTracker: analyticsTracker) { items, imageData in
                            navPath.wrappedValue.append(HomeNavRoute.scanResult(items, imageData))
                        }

                    case .scanBarcode:
                        BarcodeScanView(
                            service: foodService,
                            analyticsTracker: analyticsTracker,
                            onFound: { food in
                                let route = HomeNavRoute.scanResult(
                                    [.food(food.analysisItem())],
                                    nil
                                )

                                if navPath.wrappedValue.last == .scanBarcode {
                                    // Replace the scanner so "Back" from the
                                    // result returns to Add Food.
                                    navPath.wrappedValue[navPath.wrappedValue.count - 1] = route
                                } else {
                                    navPath.wrappedValue.append(route)
                                }
                            }
                        )

                    case .scanResult(let items, let imageData):
                        let resultVM = ScanResultViewModel(
                            items: items,
                            imageData: imageData,
                            service: foodService,
                            todayFoodVM: homeViewModel.todayFoodVM,
                            waterViewModel: homeViewModel.waterVM,
                            coordinator: coordinator,
                            analyticsTracker: analyticsTracker
                        )
                        ScanResultView(viewModel: resultVM, onFinished: popToRoot)
                        
                    case .workoutHistory:
                        WorkoutHistoryView(vm: homeViewModel.workoutVM)
                        
                    case .sleepHistory:
                        SleepHistoryView(vm: homeViewModel.sleepVM)

                    case .goals:
                        // The full personalization UI stays here, away from
                        // Home's scroll flow, so Accept/Dismiss is deliberate.
                        GoalsManagementView(goalsVM: homeViewModel.goalsVM, onEditPlan: nil)

                    }
                }
        }
        .tint(AppColors.accent)
        .onChange(of: navPath.wrappedValue) { _, newPath in
            tabBarState.isTabBarHidden = !newPath.isEmpty
        }
        .background(AppColors.background)
        .sheet(item: $editingFood) { entry in
            let vm = EditFoodViewModel(entry: entry, foodService: foodService, coordinator: coordinator, analyticsTracker: analyticsTracker)
            EditFoodView(viewModel: vm) {
                await homeViewModel.todayFoodVM.reloadAfterMutation()
                homeViewModel.todayFoodVM.notifyDataMutated()
                await homeViewModel.loadDashboardSummary(forceRefresh: true)
            }
        }
    }
    
    private var content: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                header
                
                DailySummarySectionView(homeViewModel: homeViewModel)

                HomePersonalizationLink(
                    state: homeViewModel.goalsVM.personalizationState
                ) {
                    tabBarState.isTabBarHidden = true
                    navPath.wrappedValue.append(HomeNavRoute.goals)
                }
                .padding(.horizontal, AppSpacing.paddingHorizontal)

                // Each card owns its permission state. A global Connect card
                // used to hide working activity/sleep cards whenever one
                // feature needed access.
                ActivityCard(vm: homeViewModel.activityVM, stepGoal: homeViewModel.userGoals?.dailyStepsGoal, activeCaloriesGoal: homeViewModel.userGoals?.dailyActiveCaloriesGoal, onConnect: {
                    Task { await homeViewModel.connectHealth() }
                }
                )
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                LastWorkoutCard(
                    workout: homeViewModel.workoutVM.lastWorkout,
                    state: homeViewModel.workoutVM.lastWorkoutState,
                    healthAccessDenied: homeViewModel.workoutVM.healthAccessDenied,
                    onTap: {
                        print("[Nav] tapping workout card, lastWorkout=\(homeViewModel.workoutVM.lastWorkout?.workoutType ?? "nil")")
                        tabBarState.isTabBarHidden = true
                        navPath.wrappedValue.append(HomeNavRoute.workoutHistory)
                        print("[Nav] appended workoutHistory, path=\(navPath.wrappedValue)")
                    },
                    onRetry: {
                        Task { await homeViewModel.workoutVM.loadLatest() }
                    },
                    weeklyWorkoutsGoal: homeViewModel.userGoals?.weeklyWorkoutsGoal,
                    weeklyWorkoutMinutesGoal: homeViewModel.userGoals?.weeklyWorkoutMinutesGoal,
                    weekWorkoutsCount: homeViewModel.workoutVM.weekWorkoutsCount,
                    weekWorkoutMinutes: homeViewModel.workoutVM.weekWorkoutMinutes
                )
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                SleepCard(vm: homeViewModel.sleepVM, onTap:  {
                    tabBarState.isTabBarHidden = true
                    navPath.wrappedValue.append(HomeNavRoute.sleepHistory)
                }, goals: homeViewModel.userGoals)
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                FoodSectionView(
                    todayFoodVM: homeViewModel.todayFoodVM,
                    onAddFood: {
                        tabBarState.isTabBarHidden = true
                        navPath.wrappedValue.append(HomeNavRoute.addFood)
                    },
                    onEditFood: { entry in
                        editingFood = entry
                    },
                    onDeleteFood: { id in
                        Task { await homeViewModel.deleteFood(id: id) }
                    },
                    onManageCategories: {
                        categoryManagerVM = AddFoodViewModel(
                            service: foodService,
                            coordinator: coordinator,
                            analyticsTracker: analyticsTracker,
                            todayFoodVM: homeViewModel.todayFoodVM
                        )
                    }
                )
                WaterSectionView(
                    waterVM: homeViewModel.waterVM,
                    onAddWater: {
                        tabBarState.isTabBarHidden = true
                        navPath.wrappedValue.append(HomeNavRoute.addWater)
                    },
                    onDeleteWater: { id in
                        Task { await homeViewModel.deleteWater(id: id) }
                    }
                )
            }
            .padding(.bottom, 100)
        }
        .background(AppColors.background)
        .minimizeTabBarOnScroll(
            tabBarState: tabBarState,
            isActive: { navPath.wrappedValue.isEmpty }
        )
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .refreshable {
            let task = Task { await homeViewModel.refreshAll() }
            await task.value
        }
        .onAppear {
            // Health state must refresh on every return from Sleep History;
            // only the one-time dashboard load is guarded by hasLoaded.
            Task { await homeViewModel.onAppear() }

            guard !hasLoaded else { return }
            hasLoaded = true
            Task { await homeViewModel.loadAll() }
        }
    }
    
    @ViewBuilder
    private var searchView: some View {
        if let vm = foodSearchVM {
            FoodSearchView(viewModel: vm) { food, sg, su in
                navPath.wrappedValue.append(.servingPicker(food, sg, su))
            }
        } else {
            ProgressView()
                .tint(AppColors.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    private var header: some View {
        VStack(spacing: 6) {
            Text("Home")
                .font(AppTypography.heading1)
                .foregroundColor(AppColors.textPrimary)
                .padding(.top, AppSpacing.headerPaddingTop)
        }
    }
    
    private func popToRoot() {
        navPath.wrappedValue.removeAll()
        tabBarState.isTabBarHidden = false
        tabBarState.isTabBarMinimized = false
        Task { await homeViewModel.loadDashboardSummary(forceRefresh: true) }
    }
}



private struct FoodSectionView: View {
    @Bindable var todayFoodVM: TodayFoodViewModel
    let onAddFood: () -> Void
    let onEditFood: (FoodEntry) -> Void
    let onDeleteFood: (String) -> Void
    let onManageCategories: () -> Void
    
    var body: some View {
        FoodSection(
            todayFoodVM: todayFoodVM,
            onAddFood: onAddFood,
            onEditFood: onEditFood,
            onDeleteFood: onDeleteFood,
            onManageCategories: onManageCategories
        )
        .padding(.horizontal, AppSpacing.paddingHorizontal)
    }
}

private struct WaterSectionView: View {
    @Bindable var waterVM: WaterViewModel
    let onAddWater: () -> Void
    let onDeleteWater: (String) -> Void
    
    var body: some View {
        WaterSection(
            waterViewModel: waterVM,
            onAddWater: onAddWater,
            onDeleteWater: onDeleteWater
        )
        .padding(.horizontal, AppSpacing.paddingHorizontal)
    }
}

private struct DailySummarySectionView: View {
    @Bindable var homeViewModel: HomeViewModel
    
    var body: some View {
        DailySummarySection(
            state: homeViewModel.dailySummaryState,
            goals: homeViewModel.userGoals,
            onRetry: { Task { await homeViewModel.loadDashboardSummary() } }
        )
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        
    }
}

#Preview("Home - recommendation available") {
    HomeView(
        homeViewModel: HomeFactory.makePreviewViewModel(),
        foodService: MockFoodService()
    )
    .background(AppColors.background)
    
}

#Preview("Home - review due") {
    HomeView(
        homeViewModel: HomeFactory.makePreviewViewModel(
            personalizationState: PersonalizationState(
                pending: nil,
                personalizationDue: true,
                nextAvailableAt: nil
            )
        ),
        foodService: MockFoodService()
    )
    .background(AppColors.background)

}

#Preview("Home - waiting for next review") {
    HomeView(
        homeViewModel: HomeFactory.makePreviewViewModel(
            personalizationState: PersonalizationState(
                pending: nil,
                personalizationDue: false,
                nextAvailableAt: Date().addingTimeInterval(5 * 86_400).ISO8601Format()
            )
        ),
        foodService: MockFoodService()
    )
    .background(AppColors.background)
    
}

extension HomeFactory {
    
    @MainActor
    static func makePreviewViewModel(
        personalizationState: PersonalizationState? = nil
    ) -> HomeViewModel {
        let coordinator = AppCoordinator(container: AppDependencyContainer())
        let todayFoodVM = TodayFoodViewModel(service: MockFoodService(), coordinator: coordinator)
        todayFoodVM.setPreviewState(.loaded([
            FoodEntry(id: "1", userId: "1", name: "Chicken", calories: 165, protein: 31, fat: 4, carbs: 0, foodId: nil, grams: nil, unit: "g", categoryName: nil, categoryIcon: nil,imageUrl: nil, createdAt: "2026-05-18T10:00:00Z", updatedAt: nil),
            FoodEntry(id: "2", userId: "1", name: "Rice", calories: 200, protein: 4, fat: 1, carbs: 45, foodId: nil, grams: nil, unit: "g", categoryName: nil,categoryIcon: nil, imageUrl: nil, createdAt: "2026-05-18T12:00:00Z", updatedAt: nil)
        ]))
        
        let waterVM = WaterViewModel(coordinator: coordinator, service: MockWaterService())
        waterVM.setPreviewState(.loaded([
            WaterEntry(id: "1", userId: "1", amountMl: 250, createdAt: "2026-05-18T08:00:00Z", updatedAt: nil),
            WaterEntry(id: "2", userId: "1", amountMl: 500, createdAt: "2026-05-18T10:30:00Z", updatedAt: nil)
        ]))
        
        let goalsVM = GoalsViewModel(coordinator: coordinator, service: MockGoalsService())
        goalsVM.state = .loaded(UserGoals(
            id: "1", userId: "1",
            dailyCaloriesGoal: 2200, dailyProteinGoal: 150,
            dailyFatGoal: 65, dailyCarbsGoal: 250, dailyWaterGoal: 3000,dailyStepsGoal: 3000, dailyActiveCaloriesGoal: 233, weeklyWorkoutsGoal: 231,weeklyWorkoutMinutesGoal: 675,nightlySleepMinMinutes: 45,nightlySleepMaxMinutes: 342,
            
            source: "auto", createdAt: nil, updatedAt: nil
        ))
        
        let resolvedPersonalizationState: PersonalizationState
        if let personalizationState {
            resolvedPersonalizationState = personalizationState
        } else {
            resolvedPersonalizationState = PersonalizationState(
                pending: GoalRecommendation(
                    id: "rec-1", userId: "1", status: "pending",
                    previousGoals: GoalMetrics(
                        dailyCaloriesGoal: 2200, dailyProteinGoal: 150,
                        dailyFatGoal: 65, dailyCarbsGoal: 250, dailyWaterGoal: 3000,
                        dailyStepsGoal: 8000, dailyActiveCaloriesGoal: 500,
                        weeklyWorkoutsGoal: 5, weeklyWorkoutMinutesGoal: 155,
                        nightlySleepMinMinutes: 234, nightlySleepMaxMinutes: 500
                    ),
                    recommendedGoals: GoalMetrics(
                        dailyCaloriesGoal: 2050, dailyProteinGoal: 160,
                        dailyFatGoal: 60, dailyCarbsGoal: 230, dailyWaterGoal: 3000,
                        dailyStepsGoal: 9000, dailyActiveCaloriesGoal: 550,
                        weeklyWorkoutsGoal: 6, weeklyWorkoutMinutesGoal: 180,
                        nightlySleepMinMinutes: 240, nightlySleepMaxMinutes: 510
                    ),
                    analysisPeriodStart: "2026-09-03", analysisPeriodEnd: "2026-09-17",
                    reasons: [
                        "Your weekly calories were 10% below target",
                        "Your average sleep is shorter than the recommended range"
                    ],
                    confidence: RecommendationConfidence(
                        level: "high", dataQualityScore: 0.87, trackedDays: 14,
                        weightLogsCount: 0, activityDays: 12, workoutCount: 4,
                        sleepNights: 14, adherenceStepsPct: 0.72, weightTrendKgPerWeek: nil
                    ),
                    createdAt: "2026-09-17T08:00:00Z", expiresAt: "2026-09-24T08:00:00Z",
                    acceptedAt: nil, dismissedAt: nil, suggestedPlan: nil
                ),
                personalizationDue: false,
                nextAvailableAt: nil
            )
        }
        goalsVM.personalizationState = resolvedPersonalizationState
        
        let dailySummaryVM = DailySummaryState.loaded(DailySummary(
            id: "1",
            userId: "1",
            date: "2026-05-18",
            totalCalories: 1250,
            totalProtein: 85,
            totalFat: 42,
            totalCarbs: 120,
            totalWaterMl: 1750,
            createdAt: "2026-05-18T10:00:00Z",
            updatedAt: nil
        ))
        
        let activityVM = ActivityViewModel(
            healthKit: ActivityHealthKitService()
        )
        activityVM.state = .loaded(DailyActivity(
            date: "2026-05-18",
            steps: 8543,
            activeCalories: 412,
            basalCalories: 1500,
            distanceMeters: 5200
        ))
        
        let sleepVM = SleepViewModel(
            coordinator: SleepSyncCoordinator(
                healthKitService: MockSleepHealthKit(),
                sleepService: MockSleepService(),
                cacheService: CacheService()
            )
        )
        let previewNight = HealthKitSleep(
            id: UUID(),
            startDate: Date().addingTimeInterval(-8 * 3600),
            endDate: Date(),
            timeInBedSeconds: 7.5 * 3600,
            asleepSeconds: 7 * 3600,
            awakeSeconds: 0.5 * 3600,
            coreSeconds: 4 * 3600,
            deepSeconds: 1.5 * 3600,
            remSeconds: 1.5 * 3600,
            unspecifiedSeconds: 0,
            awakenings: 1,
            segmentCount: 5,
            onsetLatencySeconds: 600,
            efficiency: 93,
            heartRateAvg: 58,
            segments: []
        )
        sleepVM.lastNight = previewNight
        sleepVM.lastNightState = .loaded(previewNight)
        sleepVM.state = .loaded([previewNight])
        
        let vm = HomeViewModel(
            coordinator: coordinator,
            dailySummaryService: MockDailySummaryService(),
            foodService: MockFoodService(),
            todayFoodVM: todayFoodVM,
            waterVM: waterVM,
            goalsVM: goalsVM,
            activityVM: activityVM,
            workoutVM: WorkoutViewModel(
                healthKit: MockHealthKit(),
                workoutService: MockWorkoutService()
            ),
            sleepVM: sleepVM,
            activitySync: MockActivitySync()
        )
        vm.dailySummaryState = dailySummaryVM
        return vm
    }
}
