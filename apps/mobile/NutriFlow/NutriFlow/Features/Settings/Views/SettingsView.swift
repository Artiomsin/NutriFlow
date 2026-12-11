import SwiftUI
import UIKit

enum SettingsNavRoute: Hashable {
    case profile
    case editProfile
    case goals
    case goalPlan
    case changePassword
}

struct SettingsView: View {
    @Bindable var viewModel: ProfileViewModel
    let goalsVM: GoalsViewModel
    let coordinator: AppCoordinator?
    let authService: AuthServiceProtocol
    var tabBarState: TabBarState = TabBarState()
    let isActive: Bool
    let weightReminderScheduler: WeightReminderScheduling
    let waterReminderScheduler: WaterReminderScheduling
    let achievementNotificationService: AchievementNotificationService
    @State private var isNotificationPermissionDenied = false
    /// Backed by the coordinator so the stack survives the root subtree
    /// recreation on in-app language change (see AppCoordinator).
    private var navPath: Binding<[SettingsNavRoute]> {
        Binding(
            get: { coordinator?.settingsPath ?? [] },
            set: { coordinator?.settingsPath = $0 }
        )
    }
    @State private var hasLoadedSettings = false
    @State private var showingTimeZoneList = false
    @State private var preferencesStore = PreferencesStore.shared
    @Environment(ThemeStore.self)
    private var themeStore

    init(viewModel: ProfileViewModel, goalsVM: GoalsViewModel, coordinator: AppCoordinator?, authService: AuthServiceProtocol, weightReminderScheduler: WeightReminderScheduling, waterReminderScheduler: WaterReminderScheduling, achievementNotificationService: AchievementNotificationService, tabBarState: TabBarState = TabBarState(), isActive: Bool = true) {
        self.viewModel = viewModel
        self.goalsVM = goalsVM
        self.coordinator = coordinator
        self.authService = authService
        self.weightReminderScheduler = weightReminderScheduler
        self.waterReminderScheduler = waterReminderScheduler
        self.achievementNotificationService = achievementNotificationService
        self.tabBarState = tabBarState
        self.isActive = isActive
    }

    var body: some View {
        let _ = print("SettingsView body")
        NavigationStack(path: navPath) {
            ScrollView {
                VStack(spacing: 24) {
                    header
                        .padding(.top, 30)

                    LazyVStack(spacing: 24) {
                        accountSection
                        goalsSection
                        healthAccessSection
                        unitsSection
                        notificationsSection
                        appearanceSection
                        timeZoneSection
                    }
                    .padding(.horizontal, AppSpacing.paddingHorizontal)
                }
                .padding(.bottom, 100)
            }
            .scrollIndicators(.hidden)
            .minimizeTabBarOnScroll(
                tabBarState: tabBarState,
                isActive: { navPath.wrappedValue.isEmpty }
            )
            .background(AppColors.background)
            .refreshable {
                let task = Task { await viewModel.loadData() }
                await task.value
            }
            .task(id: isActive) {
                guard isActive, !hasLoadedSettings else { return }
                hasLoadedSettings = true
                await viewModel.loadData()
            }
            .navigationDestination(for: SettingsNavRoute.self) { route in
                switch route {
                case .profile:
                    ProfileDisplayView(viewModel: viewModel) {
                        navPath.wrappedValue.append(.editProfile)
                    }
                case .editProfile:
                    EditProfileView(viewModel: viewModel)
                case .goals:
                    GoalsManagementView(goalsVM: goalsVM) {
                        navPath.wrappedValue.append(.goalPlan)
                    }
                case .goalPlan:
                    GoalPlanView(profileVM: viewModel, goalsVM: goalsVM)
                case .changePassword:
                    ChangePasswordView(
                        viewModel: ChangePasswordViewModel(
                            authService: authService
                        )
                    )
                }
            }
        }
        .tint(AppColors.accent)
        .alert("Notifications are disabled", isPresented: $isNotificationPermissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow notifications for NutriFlow in iPhone Settings to receive reminders.")
        }
        .sheet(isPresented: $showingTimeZoneList) {
            TimeZoneListView(
                selectedTimeZone: Binding(
                    get: { preferencesStore.timeZone },
                    set: { newValue in
                        let previousValue = preferencesStore.timeZone
                        preferencesStore.timeZone = newValue
                        preferencesStore.autoUpdateTimeZone = false

                        Task {
                            let didSave = await viewModel.updateTimeZone(newValue)
                            guard !didSave,
                                  preferencesStore.timeZone == newValue else {
                                return
                            }
                            preferencesStore.timeZone = previousValue
                        }
                    }
                ),
                onDismiss: {
                    showingTimeZoneList = false
                }
            )
        }
        .onChange(of: navPath.wrappedValue) { _, newPath in
            tabBarState.isTabBarHidden = !newPath.isEmpty
        }
    }

    private var header: some View {
        Text("Settings")
            .font(AppTypography.heading1)
            .foregroundStyle(AppColors.textPrimary)
            .frame(maxWidth: .infinity)
    }

    private var accountSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Account")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(AppColors.textTertiary)
                Spacer()
            }
            .padding(.leading, 2)

            SettingsRow(icon: "person", title: "Profile")
                .onTapGesture {
                    navPath.wrappedValue.append(.profile)
                }

            SettingsRow(icon: "lock", title: "Change Password")
                .onTapGesture {
                    navPath.wrappedValue.append(.changePassword)
                }

            SettingsRow(icon: "arrow.right.square", title: "Log Out", tint: .red)
                .onTapGesture {
                    Task {
                        await viewModel.logout()
                    }
                }
        }
    }

    private var goalsSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Goals")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(AppColors.textTertiary)
                Spacer()
            }
            .padding(.leading, 2)

            SettingsRow(icon: "target", title: "Manage Your Goals")
                .onTapGesture { navPath.wrappedValue.append(.goals) }
        }
    }

    private var healthAccessSection: some View {
        VStack(spacing: 10) {
            sectionHeader("Apple Health", icon: "heart")

            // iOS never reports read permissions for HealthKit, so any On/Off
            // label would be a guess based on sample presence. Show the exact
            // manual path instead; iOS Settings cannot open Health switches.
            VStack(alignment: .leading, spacing: 4) {
                Text("Enable in the Health app:")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColors.textPrimary)
                Text(HealthKitAccess.permissionPath)
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 12)
            .appCardSurface()
        }
    }

    private var notificationsSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Reminders")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(AppColors.textTertiary)
                Spacer()
            }
            .padding(.leading, 2)

            Toggle("Weight reminder", isOn: Binding(
                get: { weightReminderScheduler.isWeightReminderEnabled },
                set: { isEnabled in
                    Task { await setWeightRemindersEnabled(isEnabled) }
                }
            ))
            .tint(AppColors.accent)
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 14)
            .appCardSurface()

            Toggle("Achievement notifications", isOn: Binding(
                get: { achievementNotificationService.isAchievementNotificationsEnabled },
                set: { isEnabled in
                    Task { await setAchievementNotificationsEnabled(isEnabled) }
                }
            ))
            .tint(AppColors.accent)
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 14)
            .appCardSurface()

            VStack(spacing: 0) {
                Toggle("Water reminder", isOn: Binding(
                    get: { waterReminderScheduler.isWaterReminderEnabled },
                    set: { isEnabled in
                        Task { await setWaterRemindersEnabled(isEnabled) }
                    }
                ))
                .tint(AppColors.accent)

                Divider()
                    .padding(.vertical, 12)

                DatePicker(
                    "Reminder time",
                    selection: waterReminderDate,
                    displayedComponents: .hourAndMinute
                )
                .disabled(!waterReminderScheduler.isWaterReminderEnabled)
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 14)
            .appCardSurface()

            #if DEBUG
            Button(role: .destructive) {
                achievementNotificationService.resetTestState()
            } label: {
                Label("Reset achievement test state", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 14)
            .appCardSurface()
            #endif
        }
    }

    private var waterReminderDate: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: waterReminderScheduler.reminderTime.hour,
                    minute: waterReminderScheduler.reminderTime.minute,
                    second: 0,
                    of: .now
                ) ?? .now
            },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                guard let hour = components.hour, let minute = components.minute else { return }
                Task {
                    await waterReminderScheduler.updateReminderTime(
                        ReminderTime(hour: hour, minute: minute)
                    )
                }
            }
        )
    }

    private func setWeightRemindersEnabled(_ isEnabled: Bool) async {
        guard await weightReminderScheduler.setRemindersEnabled(isEnabled) else {
            isNotificationPermissionDenied = true
            return
        }
    }

    private func setWaterRemindersEnabled(_ isEnabled: Bool) async {
        guard await waterReminderScheduler.setWaterRemindersEnabled(isEnabled) else {
            isNotificationPermissionDenied = true
            return
        }
    }

    private func setAchievementNotificationsEnabled(_ isEnabled: Bool) async {
        guard await achievementNotificationService.setAchievementNotificationsEnabled(isEnabled) else {
            isNotificationPermissionDenied = true
            return
        }
    }

    private var appearanceSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Appearance")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(AppColors.textTertiary)
                Spacer()
            }
            .padding(.leading, 2)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: AppSpacing.iconSize, weight: .medium))
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Theme")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColors.textPrimary)
                        Text(themeStore.mode.title)
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    Spacer()
                }

                Picker("Theme", selection: Binding(
                    get: { themeStore.mode },
                    set: { themeStore.mode = $0 }
                )) {
                    ForEach(ThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .tint(AppColors.accent)

                Divider().opacity(0.3)

                HStack(spacing: 12) {
                    Image(systemName: "globe")
                        .font(.system(size: AppSpacing.iconSize, weight: .medium))
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Language")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColors.textPrimary)
                        Text(preferencesStore.appLanguage.title)
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    Spacer()
                }

                Picker("Language", selection: Binding(
                    get: { preferencesStore.appLanguage },
                    set: { preferencesStore.appLanguage = $0 }
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .pickerStyle(.segmented)
                .tint(AppColors.accent)
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical, 14)
            .appCardSurface()
        }
    }
    
    private var unitsSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Units")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(AppColors.textTertiary )
                Spacer()
            }
            .padding(.leading, 2)

            VStack(spacing: 0) {
                unitRow(
                    icon: "scalemass",
                    title: "Weight",
                    selection: $viewModel.preferredUnits.weight,
                    options: PreferredUnits.WeightUnit.allCases,
                    label: UnitConversion.weightPickerLabel
                )

                Divider()
                    .padding(.leading, 52)
                    .opacity(0.3)

                unitRow(
                    icon: "drop",
                    title: "Volume",
                    selection: $viewModel.preferredUnits.volume,
                    options: PreferredUnits.VolumeUnit.allCases,
                    label: UnitConversion.volumePickerLabel
                )

                Divider()
                    .padding(.leading, 52)
                    .opacity(0.3)

                unitRow(
                    icon: "bolt",
                    title: "Energy",
                    selection: $viewModel.preferredUnits.energy,
                    options: PreferredUnits.EnergyUnit.allCases,
                    label: UnitConversion.energyPickerLabel
                )
            }
            .appCardSurface()
        }
    }

    @ViewBuilder
    private func unitRow<T: Hashable>(
        icon: String,
        title: LocalizedStringKey,
        selection: Binding<T>,
        options: [T],
        label: @escaping (T) -> LocalizedStringResource
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: AppSpacing.iconSize))
                .foregroundColor(AppColors.accent)
                .frame(width: 30)

            Text(title)
                .font(.system(size: 15))
                .foregroundColor(AppColors.textPrimary)

            Spacer()

            HStack(spacing: 2) {
                ForEach(options, id: \.self) { option in
                    let active = selection.wrappedValue == option
                    Button {
                        selection.wrappedValue = option
                        PreferencesStore.shared.preferredUnits = viewModel.preferredUnits
                        Task { await viewModel.updatePreferredUnits() }
                    } label: {
                        Text(label(option))
                            .font(.system(size: 12, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? AppColors.accentOnPrimary : AppColors.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? AppColors.accent : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .padding(2)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .padding(.vertical, 12)
    }

    private var timeZoneSection: some View {
        VStack(spacing: 10) {
            sectionHeader("Time Zone", icon: "globe")

            VStack(spacing: 0) {
                // Current time zone
                Button {
                    showingTimeZoneList = true
                } label: {
                    HStack(spacing: 12) {
                    Image(systemName: "clock")
                        .font(.system(size: AppSpacing.iconSize))
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Current Time Zone")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColors.textPrimary)

                        Text(preferencesStore.timeZone)
                            .font(.system(size: 13))
                            .foregroundStyle(AppColors.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColors.textTertiary)
                        .frame(width: 32, height: 32)
                        .background(AppColors.surfaceSecondary)
                        .clipShape(Circle())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                .padding(.vertical, 14)

                Divider()
                    .padding(.leading, 52)
                    .opacity(0.3)

                // Automatic time zone
                HStack(spacing: 12) {
                    Image(systemName: "location.circle")
                        .font(.system(size: AppSpacing.iconSize))
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Automatic Time Zone")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColors.textPrimary)

                        Group {
                            if preferencesStore.autoUpdateTimeZone {
                                Text("Updates automatically when you travel.")
                            } else {
                                Text("Keep your time zone fixed.")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Toggle("", isOn: Binding(
                        get: { preferencesStore.autoUpdateTimeZone },
                        set: { isEnabled in
                            Task {
                                await viewModel.setAutoUpdateTimeZone(isEnabled)
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(AppColors.accent)
                }
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                .padding(.vertical, 14)

                if let timeZoneError = viewModel.timeZoneError {
                    Divider()
                        .opacity(0.3)

                    ErrorView(
                        error: timeZoneError,
                        onRetry: {
                            Task {
                                await viewModel.updateTimeZone(
                                    preferencesStore.timeZone
                                )
                            }
                        }
                    )
                    .padding(AppSpacing.paddingHorizontal)
                }
            }
            .appCardSurface()
        }
    }

    private func sectionHeader(_ title: LocalizedStringResource, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColors.accent)

            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(AppColors.textTertiary)

            Spacer()
        }
        .padding(.leading, 2)
    }
}

#Preview("Settings") {
    let container = AppDependencyContainer()
    let coordinator = AppCoordinator(container: container)

    let viewModel = ProfileViewModel(
        coordinator: coordinator,
        authService: MockAuthService(),
        profileService: MockProfileService(),
        userService: MockUserService()
    )

    SettingsView(
        viewModel: viewModel,
        goalsVM: GoalsViewModel(
            coordinator: coordinator,
            service: MockGoalsService()
        ),
        coordinator: coordinator,
        authService: MockAuthService(),
        weightReminderScheduler: container.weightReminderScheduler,
        waterReminderScheduler: container.waterReminderScheduler,
        achievementNotificationService: container.achievementNotificationService
    )
    .environment(container.themeStore)
}
