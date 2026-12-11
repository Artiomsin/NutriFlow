import SwiftUI
import Kingfisher

struct ServingPickerView: View {
    @State private var viewModel: ServingPickerViewModel
    let onSave: () -> Void

    @FocusState private var gramFieldFocused: Bool
    @State private var prefsStore = PreferencesStore.shared
    @State private var isActive = true
    @State private var isManagingServings = false

    init(viewModel: ServingPickerViewModel, onSave: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerSection
                macroComparison
                servingsSection
                gramInput
                if let error = viewModel.error {
                    ErrorView(error: error) { viewModel.retrySave() }
                }
                saveButton
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .dismissKeyboardOnTap(focus: $gramFieldFocused)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.background)
        .navigationTitle("Add Portion")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isActive = true
            viewModel.trackScreenView()
        }
        .task {
            await viewModel.loadServings()
        }
        .onDisappear { isActive = false; gramFieldFocused = false }
        .onChange(of: prefsStore.preferredUnits) { old, new in viewModel.convertUnits(from: old, to: new) }
        .sheet(isPresented: $isManagingServings) {
            FoodServingsView(viewModel: viewModel.makeFoodServingsViewModel())
                .presentationDetents([.large])
        }
    }

    private var headerSection: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(AppColors.surface)
                    .frame(width: 72, height: 72)

                if let imageURL = viewModel.food.imageUrl.flatMap(ImageURLResolver.resolve) {
                    ZStack {
                        FoodImagePlaceholder(cornerRadius: 14, iconSize: 30)

                        NutriflowImage(url: imageURL)
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    FoodImagePlaceholder(cornerRadius: 14, iconSize: 30)
                        .frame(width: 72, height: 72)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.food.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppColors.textPrimary)
                    .lineLimit(2)

                if let brand = viewModel.food.brand, !brand.isEmpty, brand != "NOT A BRANDED ITEM" {
                    Text(brand)
                        .font(.subheadline)
                        .foregroundColor(AppColors.textSecondary)
                }

                SourceBadge(source: viewModel.food.source)
            }

            Spacer()
        }
    }

    private var macroComparison: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Per 100g")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColors.textSecondary)
                Spacer()
                Text("For \(UnitConversion.formatPortionAmount(grams: viewModel.grams, unit: viewModel.suggestedUnit ?? "g", preferred: prefsStore.preferredUnits))")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColors.accent)
            }

            HStack(spacing: 8) {
                MacroCard(
                    label: "Calories",
                    per100: UnitConversion.formatEnergyValueText(kcal: viewModel.food.caloriesPer100g, preferred: prefsStore.preferredUnits),
                    total: UnitConversion.formatEnergyValueText(kcal: viewModel.calculatedCalories, preferred: prefsStore.preferredUnits),
                    color: .orange,
                    unit: UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits)
                )
                MacroCard(
                    label: "Protein",
                    per100: macroText(viewModel.food.proteinPer100g),
                    total: macroText(viewModel.calculatedProtein),
                    color: Color(red: 0.9, green: 0.3, blue: 0.3),
                    unit: ""
                )
                MacroCard(
                    label: "Fat",
                    per100: macroText(viewModel.food.fatPer100g),
                    total: macroText(viewModel.calculatedFat),
                    color: Color(red: 0.2, green: 0.5, blue: 0.9),
                    unit: ""
                )
                MacroCard(
                    label: "Carbs",
                    per100: macroText(viewModel.food.carbsPer100g),
                    total: macroText(viewModel.calculatedCarbs),
                    color: Color(red: 0.2, green: 0.7, blue: 0.3),
                    unit: ""
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppColors.surface)
        )
    }

    private var servingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Preset servings")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                Spacer()

                if viewModel.canManageServings {
                    Button {
                        isManagingServings = true
                    } label: {
                        Label("Configure portions", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColors.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppColors.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.isLoading && viewModel.servings.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(AppColors.accent)
                    Spacer()
                }
                .padding(.vertical, 8)
            } else if let error = viewModel.servingsError {
                ErrorView(error: error) { viewModel.retryLoadServings() }
            } else if viewModel.servings.isEmpty {
                Text("No preset servings yet. Add one to log this food faster next time.")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            } else {
                ServingPresetGrid(
                    servings: viewModel.servings,
                    selectedID: viewModel.selectedServing?.id,
                    onSelect: { serving in
                        viewModel.selectPreset(serving)
                    },
                    amountText: { serving in
                        "\(viewModel.gramsToDisplay(serving.grams)) \(viewModel.displayUnit)"
                    }
                )
            }
        }
    }

    private var gramInput: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Custom amount")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                Spacer()

                if let sg = viewModel.suggestedGrams {
                    Button("\(viewModel.gramsToDisplay(sg)) \(viewModel.displayUnit)") {
                        viewModel.selectSuggested(sg)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(AppColors.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AppColors.accent.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppLocalization.serverText(viewModel.suggestedUnit == "ml"
                         ? (prefsStore.preferredUnits.volume == .imperial ? "Fluid Ounces" : "Milliliters")
                         : (prefsStore.preferredUnits.weight == .imperial ? "Ounces" : "Grams")))
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)

                    TextField("", text: $viewModel.gramsText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.decimalPad)
                        .focused($gramFieldFocused)
                        .foregroundColor(AppColors.textPrimary)
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.medium)
                                .fill(AppColors.surfaceSecondary)
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.medium)
                                        .stroke(AppColors.border, lineWidth: 1)
                                )
                        )
                        .onChange(of: viewModel.gramsText) { _, _ in
                            viewModel.clearFieldError("grams")
                        }
                }
                Text(viewModel.displayUnit)
                    .font(.title3.weight(.medium))
                    .foregroundColor(AppColors.textSecondary)
            }

            if let fieldError = viewModel.fieldErrors["grams"] {
                Text(fieldError)
                    .font(.caption)
                    .foregroundStyle(AppColors.error)
            }
        }
    }

    private var saveButton: some View {
        Button {
            gramFieldFocused = false
            Task {
                guard await viewModel.save() else { return }
                if isActive { onSave() }
            }
        } label: {
            HStack(spacing: 8) {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppColors.accentOnPrimary)
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.subheadline)
                    Text("Add to Diary — \(UnitConversion.formatEnergy(kcal: viewModel.calculatedCalories, preferred: prefsStore.preferredUnits))")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                LinearGradient(
                    gradient: Gradient(colors: [AppColors.accent, AppColors.accent.opacity(0.8)]),
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .foregroundColor(AppColors.accentOnPrimary)
            .shadow(color: AppColors.accent.opacity(0.3), radius: 12, y: 6)
        }
        .disabled(viewModel.isLoading || !viewModel.isValid)
        .opacity((viewModel.isLoading || !viewModel.isValid) ? 0.6 : 1)
        .animation(.easeInOut(duration: 0.2), value: viewModel.grams)
    }

    /// A missing macro is unknown data, not a zero amount — showing "0 g" here would
    /// claim the food contains none, while the payload stores nil.
    private func macroText(_ grams: Double?) -> String {
        guard let grams else { return "—" }
        return UnitConversion.formatMacro(grams: grams, preferred: prefsStore.preferredUnits)
    }
}

private struct MacroCard: View {
    let label: LocalizedStringResource
    let per100: String
    let total: String
    let color: Color
    let unit: String

    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(AppColors.textTertiary)

            Text(total)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(color)
                .contentTransition(.numericText())
                .animation(.snappy, value: total)

            HStack(spacing: 2) {
                Text(per100)
                    .font(.system(size: 9, weight: .medium))
                Text(unit)
                    .font(.system(size: 8))
            }
            .foregroundColor(AppColors.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(color.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.12), lineWidth: 0.5)
        )
    }
}

#Preview {
    let food = CatalogFood(
        id: "1",
        name: "Chicken Breast",
        categoryId: nil,
        categoryName: nil,
        brand: "Organic Farms",
        caloriesPer100g: 165,
        proteinPer100g: 31,
        fatPer100g: 4,
        carbsPer100g: 0,
        barcode: nil,
        imageUrl: nil,
        source: "openfoodfacts",
        createdBy: nil,
        createdAt: "",
        updatedAt: "",
        servings: [
            FoodServing(
                id: "user-1",
                foodId: "1",
                name: "1 breast",
                grams: 200,
                source: .user,
                createdBy: "user-1",
                createdAt: nil
            ),
            FoodServing(
                id: "system-1",
                foodId: "1",
                name: "100 g",
                grams: 100,
                source: .system,
                createdBy: nil,
                createdAt: nil
            ),
            FoodServing(
                id: "system-2",
                foodId: "1",
                name: "1 oz",
                grams: 28.35,
                source: .system,
                createdBy: nil,
                createdAt: nil
            )
        ]
    )

    let service = MockFoodService(foodById: food)

    NavigationStack {
        ServingPickerView(
            viewModel: ServingPickerViewModel(
                food: food,
                service: service,
                todayFoodVM: TodayFoodViewModel(service: service, coordinator: nil),
                suggestedGrams: 200,
                suggestedUnit: nil,
                coordinator: nil
            ),
            onSave: {}
        )
    }
}
