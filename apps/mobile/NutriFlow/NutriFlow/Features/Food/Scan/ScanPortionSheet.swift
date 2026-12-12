import SwiftUI

/// Compact portion picker for the scan result cards.
///
/// The sheet only applies a weight: tapping a portion fills the card's weight
/// field and closes, exactly like typing that amount. Portions are managed in
/// the existing screens behind the "Configure" actions, so this view never
/// creates or edits anything itself.
struct ScanPortionSheet: View {
    let viewModel: ScanResultViewModel
    let target: ScanResultViewModel.PortionTarget

    @Environment(\.dismiss) private var dismiss
    @State private var isManagingProductPortions = false
    @State private var isManagingPersonalPortions = false

    private var productServings: [FoodServing] {
        viewModel.servings(for: target)
    }

    private var personalServings: [FoodServing] {
        viewModel.personalTemplates.map { template in
            FoodServing(
                id: template.id,
                foodId: target.foodID ?? "",
                name: template.name,
                grams: template.grams,
                source: .user,
                createdBy: nil,
                createdAt: template.createdAt
            )
        }
    }

    private var isEmpty: Bool {
        productServings.isEmpty && personalServings.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    if viewModel.isLoadingPortions && isEmpty {
                        ServingPresetRowsSkeleton()
                            .padding(.vertical, 6)
                    } else {
                        if let error = viewModel.portionsError {
                            ErrorView(error: error) { viewModel.retryPortions() }
                        }

                        if target.foodID != nil {
                            productSection
                        }

                        personalSection
                    }
                }
                .padding(20)
            }
            .background(AppColors.background)
            .navigationTitle("Portions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(AppColors.accent)
                }
            }
            .sheet(isPresented: $isManagingProductPortions) {
                if let foodID = target.foodID,
                   let servingsViewModel = viewModel.makeFoodServingsViewModel(foodID: foodID) {
                    FoodServingsView(viewModel: servingsViewModel)
                        .presentationDetents([.large])
                }
            }
            .sheet(
                isPresented: $isManagingPersonalPortions,
                onDismiss: {
                    Task { await viewModel.reloadPersonalPortions() }
                }
            ) {
                PersonalServingsView(viewModel: viewModel.makePersonalServingsViewModel())
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(target.name)
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(2)

            Text("Tap a portion to fill the weight.")
                .font(.footnote)
                .foregroundStyle(AppColors.textSecondary)
        }
    }

    @ViewBuilder
    private var productSection: some View {
        if !productServings.isEmpty {
            section(
                title: "Product portions",
                actionTitle: nil,
                action: nil
            ) {
                ServingPresetGrid(
                    servings: productServings,
                    onSelect: { serving in
                        viewModel.apply(serving: serving)
                        dismiss()
                    },
                    amountText: amountText
                )
            }
        } else if viewModel.portionsError == nil && !viewModel.isLoadingPortions {
            section(
                title: "Product portions",
                actionTitle: configureProductTitle,
                action: configureProductAction
            ) {
                Text("No portions yet")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var personalSection: some View {
        if !personalServings.isEmpty {
            section(
                title: "My Portions",
                actionTitle: "Add portion",
                action: { isManagingPersonalPortions = true }
            ) {
                ServingPresetGrid(
                    servings: personalServings,
                    onSelect: { serving in
                        viewModel.apply(serving: serving)
                        dismiss()
                    },
                    amountText: amountText
                )
            }
        } else {
            section(
                title: "My Portions",
                actionTitle: "Add portion",
                action: { isManagingPersonalPortions = true }
            ) {
                Text("No personal portions")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    private var canConfigureProductPortions: Bool {
        viewModel.canConfigurePortions(for: target)
    }

    private var configureProductTitle: LocalizedStringKey? {
        canConfigureProductPortions ? "Configure portions" : nil
    }

    private var configureProductAction: (() -> Void)? {
        canConfigureProductPortions ? { isManagingProductPortions = true } : nil
    }

    private func section<Content: View>(
        title: LocalizedStringKey,
        actionTitle: LocalizedStringKey?,
        action: (() -> Void)?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)

                Spacer(minLength: 8)

                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColors.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppColors.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            content()
        }
    }

    private func amountText(_ serving: FoodServing) -> String {
        UnitConversion.formatPortionAmount(
            grams: serving.grams,
            unit: target.unit,
            preferred: viewModel.preferredUnits
        )
    }
}

#Preview {
    ScanPortionSheetPreview()
}

private struct ScanPortionSheetPreview: View {
    @State private var viewModel: ScanResultViewModel

    init() {
        let container = AppDependencyContainer()
        let coordinator = AppCoordinator(container: container)
        let service = MockFoodService()
        _viewModel = State(initialValue: ScanResultViewModel(
            items: [
                .food(FoodAnalysisItem(
                    name: "Chicken breast",
                    category: "Meat",
                    grams: 150,
                    calories: 165,
                    protein: 31,
                    fat: 3.6,
                    carbs: 0,
                    unit: "g",
                    imageUrl: nil,
                    confidence: 0.9,
                    foodId: nil,
                    barcode: nil,
                    source: "ai",
                    aiCalories: 165,
                    catalogCalories: nil,
                    catalogCaloriesPer100g: nil,
                    catalogProteinPer100g: nil,
                    catalogFatPer100g: nil,
                    catalogCarbsPer100g: nil
                ))
            ],
            imageData: nil,
            service: service,
            todayFoodVM: TodayFoodViewModel(service: service, coordinator: coordinator),
            waterViewModel: WaterViewModel(coordinator: coordinator, service: MockWaterService()),
            coordinator: nil
        ))
    }

    var body: some View {
        if let target = viewModel.portionTarget {
            ScanPortionSheet(viewModel: viewModel, target: target)
        } else {
            Button("Open portions") {
                viewModel.openPortions(for: viewModel.items[0].id)
            }
        }
    }
}
