import SwiftUI

struct ProfileDisplayView: View {
    @Bindable var viewModel: ProfileViewModel
    let onEdit: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        ZStack {
            AppColors.background.ignoresSafeArea()

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    if case .loaded = viewModel.state {
                        VStack(spacing: 16) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: AppSpacing.avatarSize))
                                .foregroundColor(AppColors.accent)

                            VStack(spacing: 12) {
                                VStack(spacing: 4) {
                                    Text("\(viewModel.firstName) \(viewModel.lastName)")
                                        .font(.title2.bold())
                                        .foregroundColor(AppColors.textPrimary)

                                    Text(viewModel.email)
                                        .font(.subheadline)
                                        .foregroundColor(AppColors.textSecondary)
                                }

                                Button {
                                    onEdit()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "pencil")
                                        Text("Edit profile")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(AppColors.accentOnPrimary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(AppColors.accent)
                                    .cornerRadius(AppRadius.small)
                                }
                            }
                        }
                        .padding(.top, 40)

                        VStack(spacing: 16) {
                            ProfileInfoCard(
                                icon: "scalemass",
                                title: "Weight",
                                value: viewModel.weight.isEmpty
                                    ? Text("Not set")
                                    : Text(verbatim: "\(viewModel.weight) \(UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits, locale: locale))")
                            )
                            ProfileInfoCard(
                                icon: "ruler",
                                title: "Height",
                                value: viewModel.height.isEmpty
                                    ? Text("Not set")
                                    : Text(verbatim: "\(viewModel.height) \(UnitConversion.heightUnitLabel(preferred: viewModel.preferredUnits, locale: locale))")
                            )
                            ProfileInfoCard(
                                icon: "calendar",
                                title: "Age",
                                value: viewModel.age.isEmpty ? Text("Not set") : (Int(viewModel.age).map { Text("\($0) years") } ?? Text(verbatim: viewModel.age))
                            )
                            ProfileInfoCard(
                                icon: "figure.stand",
                                title: "Gender",
                                value: Text(viewModel.gender?.displayName ?? "Not set")
                            )
                            ProfileInfoCard(
                                icon: "target",
                                title: "Goal",
                                value: Text(viewModel.goal?.displayName ?? "Not set")
                            )
                            ProfileInfoCard(
                                icon: "figure.walk",
                                title: "Activity",
                                value: Text(viewModel.activityLevel?.displayName ?? "Not set")
                            )
                            ProfileInfoCard(
                                icon: "clock",
                                title: "Time Zone",
                                value: Text(verbatim: PreferencesStore.shared.timeZone)
                            )
                        }
                    } else if case .loading = viewModel.state {
                        ProfileSkeletonContent()
                    } else if case .empty = viewModel.state {
                        VStack(spacing: 16) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: AppSpacing.avatarSize))
                                .foregroundColor(AppColors.accent)
                            Text("No profile data. Please create your profile.")
                                .foregroundColor(AppColors.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    } else if case .saving = viewModel.state {
                        ProgressView()
                            .tint(.white)
                    } else if case .error(let error) = viewModel.state {
                        // ErrorView renders EmptyView for .cancelled, and this branch is the
                        // only thing on screen, so fall back to the spinner instead of a blank view.
                        if error == .cancelled {
                            ProgressView()
                                .tint(.white)
                        } else {
                            ErrorView(
                                error: error,
                                onRetry: { Task { await viewModel.loadData() } }
                            )
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                .padding(.bottom, AppSpacing.bottomPadding)
                .frame(minHeight: geo.size.height - AppSpacing.bottomPadding)
                }
                .scrollContentBackground(.hidden)
                .background(AppColors.background)
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.trackScreen("profile") }
    }
}

#Preview("Profile Display") {
    let container = AppDependencyContainer()
    let coordinator = AppCoordinator(container: container)
    let viewModel = ProfileViewModel(
        coordinator: coordinator,
        authService: MockAuthService(),
        profileService: MockProfileService(),
        userService: MockUserService()
    )
    NavigationStack {
        ProfileDisplayView(viewModel: viewModel, onEdit: {})
            .task { await viewModel.loadData() }
    }
    
}
