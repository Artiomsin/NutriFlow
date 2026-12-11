import SwiftUI
import GoogleSignIn

@main
struct NutriflowApp: App {

    private let container = AppDependencyContainer()
    private let coordinator: AppCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences = PreferencesStore.shared
    @State private var hasRecordedActive = false

    init() {
        let coordinator = AppCoordinator(container: container)
        self.coordinator = coordinator

        print("NutriflowApp created")
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                AppColors.background.ignoresSafeArea()

                coordinator.startView()
                    .id(coordinator.route)
                    // Some chart labels and values are resolved outside SwiftUI's
                    // localizable-text initializers. Recreate the route subtree so
                    // they are recalculated when the in-app language changes.
                    .id(preferences.appLanguage)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.35), value: coordinator.route)
            }
           
            .environment(container.themeStore)
            .environment(\.imageCacheService, container.imageCacheService)
            .environment(\.locale, preferences.appLanguage.locale)
            .preferredColorScheme(
                            container.themeStore.mode.colorScheme
                        )
            
            .task {
                container.analyticsTracker.track(.appLaunched)
                await coordinator.bootstrap()
                coordinator.restorePendingNotification()

                guard coordinator.route == .main else { return }
                await container.weightReminderScheduler.ensureScheduledIfEnabled()
                await container.waterReminderScheduler.ensureScheduledIfEnabled()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    if hasRecordedActive {
                        container.analyticsTracker.track(.appForeground)
                    } else {
                        hasRecordedActive = true
                    }

                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        coordinator.restorePendingNotification()
                    }
                case .background:
                    container.analyticsTracker.track(.appBackground)
                default:
                    break
                }
            }
            .onOpenURL { url in
                GIDSignIn.sharedInstance.handle(url)
            }
        }
    }
}
