import SwiftUI

/// Entry point for maintaining the user's food library, reusable portions, and categories.
struct FoodManagementView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: AddFoodViewModel
    @State private var isShowingFoods = false
    @State private var isShowingPortions = false
    @State private var isShowingCategories = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    FoodManagementHeader()

                    FoodManagementOptionCard(
                        title: "My Foods",
                        subtitle: "Your products, their nutrition, and categories.",
                        systemImage: "square.and.pencil",
                        tint: AppColors.accent
                    ) {
                        isShowingFoods = true
                    }

                    FoodManagementOptionCard(
                        title: "My Portions",
                        subtitle: "Reusable portions and the foods they are attached to.",
                        systemImage: "scalemass",
                        tint: AppColors.success
                    ) {
                        isShowingPortions = true
                    }

                    FoodManagementOptionCard(
                        title: "Categories",
                        subtitle: "Create and organize the categories in your food library.",
                        systemImage: "tag.fill",
                        tint: .orange
                    ) {
                        isShowingCategories = true
                    }
                }
                .padding(20)
            }
            .background(AppColors.background.ignoresSafeArea())
            .navigationTitle("Manage Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss.callAsFunction)
                        .foregroundStyle(AppColors.accent)
                }
            }
            .sheet(isPresented: $isShowingFoods) {
                NavigationStack {
                    CategoryFoodsView(
                        availableCategories: viewModel.categories,
                        viewModel: viewModel.makeAllPersonalDishesViewModel(),
                        onCategoriesChanged: viewModel.refreshAfterCategoryChange
                    )
                }
            }
            .sheet(isPresented: $isShowingPortions) {
                PersonalServingsView(viewModel: viewModel.makePersonalServingsViewModel())
            }
            .sheet(isPresented: $isShowingCategories) {
                CategoryManagerView(viewModel: viewModel)
            }
            .task {
                await viewModel.loadCategories()
            }
        }
    }
}

private struct FoodManagementHeader: View {
    var body: some View {
        AppCard {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Food library")
                        .font(.headline)
                        .foregroundStyle(AppColors.textPrimary)
                    Text("Keep your foods, portions, and categories organized.")
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                }
            } icon: {
                Image(systemName: "fork.knife.circle.fill")
                    .font(.title)
                    .foregroundStyle(AppColors.accent)
            }
        }
    }
}

private struct FoodManagementOptionCard: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(tint)
                    .frame(width: 48, height: 48)
                    .background(tint.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(AppColors.textPrimary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.subheadline.bold())
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.large))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .stroke(tint.opacity(0.18), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}
