import SwiftUI
import Kingfisher

/// Manage the reusable portions of a product.
///
/// System portions are read-only; personal portions can be added, edited, and
/// deleted. Changes are pushed to the serving picker while this screen is open.
struct FoodServingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var viewModel: FoodServingsViewModel
    @State private var isEditorPresented = false
    @State private var servingToDelete: FoodServing?
    @State private var prefsStore = PreferencesStore.shared

    init(viewModel: FoodServingsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    portionOverview

                    if viewModel.isLoading && viewModel.servings.isEmpty {
                        loadingState
                    } else if let error = viewModel.error, viewModel.servings.isEmpty {
                        ErrorView(error: error) { viewModel.retryLoad() }
                    } else {
                        if viewModel.servings.isEmpty {
                            emptyState
                        }

                        if !viewModel.personalServings.isEmpty {
                            servingSection(
                                title: "My Portions",
                                subtitle: "Reusable portions you attached to this food.",
                                servings: viewModel.personalServings,
                                isPersonal: true
                            )
                        }

                        if !viewModel.systemServings.isEmpty {
                            servingSection(
                                title: "Default Portions",
                                subtitle: "Provided with this food. They’re ready to use.",
                                servings: viewModel.systemServings,
                                isPersonal: false
                            )
                        }

                        if let error = viewModel.error {
                            ErrorView(error: error) { viewModel.retryLoad() }
                        }
                    }
                }
                .padding(20)
            }
            .background(AppColors.background.ignoresSafeArea())
            .navigationTitle("Portions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(AppColors.accent)
                }

                if viewModel.canManage {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            addPortion()
                        } label: {
                            Image(systemName: "plus")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(AppColors.accent)
                        .accessibilityLabel("Add portion")
                    }
                }
            }
            .task {
                viewModel.trackScreenView()
                await viewModel.load()
            }
            .sheet(isPresented: $isEditorPresented) {
                FoodServingEditorView(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .alert(
                "Remove portion from this food?",
                isPresented: Binding(
                    get: { servingToDelete != nil },
                    set: { if !$0 { servingToDelete = nil } }
                ),
                presenting: servingToDelete
            ) { serving in
                Button("Remove", role: .destructive) {
                    servingToDelete = nil
                    Task { _ = await viewModel.delete(serving) }
                }
                Button("Cancel", role: .cancel) {
                    servingToDelete = nil
                }
            } message: { serving in
                Text("“\(serving.name)” stays in My Portions and can still be used with its other foods. Diary entries stay unchanged.")
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            foodImage

            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.food.name)
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)

                if let brand = brandText {
                    Text(brand)
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    sourceBadge

                    if let category = categoryText {
                        Label(category, systemImage: "tag.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppColors.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(AppColors.surfaceSecondary, in: .capsule)
                    }
                }

                HStack(spacing: 5) {
                    macroBadge(
                        title: "P",
                        grams: viewModel.food.proteinPer100g ?? 0,
                        color: AppColors.success
                    )
                    macroBadge(
                        title: "F",
                        grams: viewModel.food.fatPer100g ?? 0,
                        color: .orange
                    )
                    macroBadge(
                        title: "C",
                        grams: viewModel.food.carbsPer100g ?? 0,
                        color: .blue
                    )

                    Spacer(minLength: 2)

                    Text("per 100 g")
                        .font(.caption2)
                        .foregroundStyle(AppColors.textTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(UnitConversion.formatEnergyValueText(
                        kcal: viewModel.food.caloriesPer100g,
                        preferred: prefsStore.preferredUnits
                    ))
                    .font(.subheadline.bold())
                    .foregroundStyle(AppColors.accent)

                    Text(UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits))
                        .font(.caption)
                        .foregroundStyle(AppColors.textSecondary)
                }

                Text(portionCountText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(14)
        .appCardSurface(cornerRadius: AppRadius.large)
    }

    @ViewBuilder
    private var foodImage: some View {
        if let imageURL = viewModel.food.imageUrl.flatMap(ImageURLResolver.resolve) {
            ZStack {
                FoodImagePlaceholder(cornerRadius: AppRadius.medium, iconSize: 30)
                NutriflowImage(url: imageURL)
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
        } else {
            FoodImagePlaceholder(cornerRadius: AppRadius.medium, iconSize: 30)
                .frame(width: 84, height: 84)
        }
    }

    private var brandText: String? {
        guard let brand = viewModel.food.brand?.trimmingCharacters(in: .whitespacesAndNewlines),
              !brand.isEmpty,
              brand != "NOT A BRANDED ITEM" else {
            return nil
        }
        return brand
    }

    private var categoryText: String? {
        guard let category = viewModel.food.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !category.isEmpty else {
            return nil
        }
        return category
    }

    private var isPersonalFood: Bool {
        viewModel.food.source == "user"
    }

    private var sourceBadge: some View {
        Text(AppLocalization.serverText(isPersonalFood ? "Personal" : "System", locale: locale))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isPersonalFood ? AppColors.accent : AppColors.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                (isPersonalFood ? AppColors.accent : AppColors.surfaceSecondary)
                    .opacity(isPersonalFood ? 0.12 : 1),
                in: .capsule
            )
    }

    private var portionCountText: String {
        let count = viewModel.servings.count
        return count == 1
            ? AppLocalization.string( "\(count) portion", locale: locale)
            : AppLocalization.string( "\(count) portions", locale: locale)
    }

    private func macroBadge(title: String, grams: Double, color: Color) -> some View {
        Text("\(title) \(UnitConversion.formatMacro(grams: grams, preferred: prefsStore.preferredUnits, locale: locale))")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: .capsule)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
    }

    private var loadingState: some View {
        ServingsListSkeleton(rowCount: 2)
    }

    private var portionOverview: some View {
        HStack(spacing: 10) {
            PortionStat(
                title: "All portions",
                value: viewModel.servings.count,
                icon: "scalemass.fill",
                tint: AppColors.accent
            )
            PortionStat(
                title: "My portions",
                value: viewModel.personalServings.count,
                icon: "person.fill",
                tint: AppColors.success
            )
            PortionStat(
                title: "Default",
                value: viewModel.systemServings.count,
                icon: "lock.fill",
                tint: AppColors.textSecondary
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(viewModel.servings.count) portions: \(viewModel.personalServings.count) personal and \(viewModel.systemServings.count) default")
    }

    private var emptyState: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "scalemass")
                    .font(.title2)
                    .foregroundStyle(AppColors.accent)

                Text("No portions yet")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)

                Text("Add familiar portions like “1 cup” or “1 breast” so you can log this food faster next time.")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.canManage {
                    Button {
                        addPortion()
                    } label: {
                        Label("Add Portion", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(AppColors.accent)
                    .padding(.top, 2)
                }
            }
        }
    }

    private func servingSection(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        servings: [FoodServing],
        isPersonal: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isPersonal ? "person.fill" : "lock.fill")
                    .font(.caption.bold())
                    .foregroundStyle(isPersonal ? AppColors.accent : AppColors.textSecondary)
                    .frame(width: 32, height: 32)
                    .background((isPersonal ? AppColors.accent : AppColors.textTertiary).opacity(0.12), in: .circle)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(AppColors.textPrimary)

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppColors.textSecondary)
                }

                Spacer(minLength: 8)

                Text("\(servings.count)")
                    .font(.subheadline.bold())
                    .foregroundStyle(isPersonal ? AppColors.accent : AppColors.textSecondary)
                    .frame(minWidth: 30, minHeight: 30)
                    .background((isPersonal ? AppColors.accent : AppColors.textTertiary).opacity(0.12), in: .circle)
            }

            ForEach(servings) { serving in
                FoodServingRow(
                    serving: serving,
                    amount: viewModel.formattedAmount(for: serving),
                    isDeleting: viewModel.deletingServingID == serving.id,
                    onEdit: serving.isPersonal
                        ? { edit(serving) }
                        : nil,
                    onDelete: serving.isPersonal
                        ? { servingToDelete = serving }
                        : nil
                )
            }
        }
    }

    private func addPortion() {
        viewModel.startAdding()
        isEditorPresented = true
    }

    private func edit(_ serving: FoodServing) {
        viewModel.startEditing(serving)
        isEditorPresented = true
    }
}

/// Add or edit a single personal portion.
private struct FoodServingEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: FoodServingsViewModel

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case grams
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let amount = viewModel.draftAmountSummary {
                        AppCard {
                            HStack(spacing: 12) {
                                Image(systemName: "scalemass.fill")
                                    .font(.title3)
                                    .foregroundStyle(AppColors.accent)
                                    .frame(width: 40, height: 40)
                                    .background(AppColors.accent.opacity(0.12), in: .circle)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(amount)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(AppColors.textPrimary)

                                    if let calories = viewModel.draftCaloriesSummary {
                                        Text("About \(calories)")
                                            .font(.caption)
                                            .foregroundStyle(AppColors.textSecondary)
                                    }
                                }

                                Spacer(minLength: 0)
                            }
                        }
                    }

                    AppCard {
                        VStack(alignment: .leading, spacing: 14) {
                            sectionLabel("Portion", icon: "tag.fill")

                            AppTextField(
                                title: "Name",
                                text: $viewModel.draftName,
                                submitLabel: .next,
                                focus: $focusedField,
                                focusValue: .name,
                                errorMessage: viewModel.fieldErrors["name"]
                            ) {
                                focusedField = .grams
                            }
                            .onChange(of: viewModel.draftName) { _, _ in
                                viewModel.clearFieldError("name")
                            }

                            AppTextField(
                                title: viewModel.amountFieldTitle,
                                text: $viewModel.draftGrams,
                                keyboardType: .decimalPad,
                                submitLabel: .done,
                                focus: $focusedField,
                                focusValue: .grams,
                                errorMessage: viewModel.fieldErrors["grams"]
                            ) {
                                focusedField = nil
                            }
                            .onChange(of: viewModel.draftGrams) { _, _ in
                                viewModel.clearFieldError("grams")
                            }
                        }
                    }

                    if let error = viewModel.error {
                        ErrorView(error: error) { viewModel.retrySave() }
                    }
                }
                .padding(20)
            }
            .background(AppColors.background.ignoresSafeArea())
            .navigationTitle(viewModel.isEditing ? "Edit Portion" : "Add Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.cancelEditing()
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(viewModel.isSaving)
                }
            }
            .onAppear {
                if viewModel.draftName.isEmpty {
                    focusedField = .name
                }
            }
        }
    }

    private func save() {
        focusedField = nil
        Task {
            guard await viewModel.save() else { return }
            dismiss()
        }
    }

    private func sectionLabel(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(AppColors.accent)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
        }
    }
}

private struct FoodServingRow: View {
    let serving: FoodServing
    let amount: String
    let isDeleting: Bool
    let onEdit: (() -> Void)?
    let onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: serving.isPersonal ? "person.fill" : "fork.knife")
                .font(.caption.weight(.bold))
                .foregroundStyle(serving.isPersonal ? AppColors.accent : AppColors.textSecondary)
                .frame(width: 44, height: 44)
                .background(
                    (serving.isPersonal ? AppColors.accent : AppColors.textTertiary).opacity(0.12),
                    in: .circle
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(serving.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)

                Text(AppLocalization.serverText(serving.isPersonal ? "Personal portion" : "Default portion"))
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }

            Spacer(minLength: 8)

            Text(amount)
                .font(.subheadline.bold())
                .foregroundStyle(serving.isPersonal ? AppColors.accent : AppColors.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background((serving.isPersonal ? AppColors.accent : AppColors.surfaceSecondary).opacity(serving.isPersonal ? 0.12 : 1), in: .capsule)

            if isDeleting {
                ProgressView()
                    .tint(AppColors.accent)
            } else if serving.isPersonal {
                HStack(spacing: 8) {
                    if let onEdit {
                        Button {
                            onEdit()
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppColors.accent)
                                .padding(8)
                                .background(AppColors.accent.opacity(0.1), in: .circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit \(serving.name)")
                    }

                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppColors.error)
                                .padding(8)
                                .background(AppColors.error.opacity(0.1), in: .circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(serving.name)")
                    }
                }
            }
        }
        .padding(12)
        .background((serving.isPersonal ? AppColors.accent.opacity(0.035) : AppColors.surface), in: .rect(cornerRadius: AppRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.border.opacity(0.5), lineWidth: 1)
        }
    }
}

private struct PortionStat: View {
    let title: LocalizedStringResource
    let value: Int
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.12), in: .circle)

            Text("\(value)")
                .font(.title3.bold())
                .foregroundStyle(AppColors.textPrimary)

            Text(title)
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColors.surface, in: .rect(cornerRadius: AppRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.border.opacity(0.5), lineWidth: 1)
        }
    }
}

private func previewServingsFood(servings: [FoodServing]?) -> CatalogFood {
    CatalogFood(
        id: "1",
        name: "Chicken Breast",
        categoryId: nil,
        categoryName: "Meat",
        brand: "Organic Farms",
        caloriesPer100g: 165,
        proteinPer100g: 31,
        fatPer100g: 4,
        carbsPer100g: 0,
        barcode: nil,
        imageUrl: nil,
        source: "local",
        createdBy: nil,
        createdAt: "",
        updatedAt: "",
        servings: servings
    )
}

/// Keeps the preview food returned by `getFoodById`, so the manager's initial
/// reload does not replace the sample portions with the canned mock food.
private func previewFoodService(for food: CatalogFood) -> MockFoodService {
    MockFoodService(foodById: food)
}

#Preview("Manage Portions") {
    let food = previewServingsFood(servings: [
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
            id: "user-2",
            foodId: "1",
            name: "Half breast",
            grams: 100,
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
        ),
        FoodServing(
            id: "system-3",
            foodId: "1",
            name: "1 cup, diced",
            grams: 140,
            source: .system,
            createdBy: nil,
            createdAt: nil
        )
    ])

    FoodServingsView(
        viewModel: FoodServingsViewModel(
            food: food,
            service: previewFoodService(for: food),
            coordinator: nil
        )
    )
}

#Preview("Manage Portions – Empty") {
    let food = previewServingsFood(servings: nil)

    FoodServingsView(
        viewModel: FoodServingsViewModel(
            food: food,
            service: previewFoodService(for: food),
            coordinator: nil
        )
    )
}

#Preview("Add Portion") {
    let food = previewServingsFood(servings: nil)

    FoodServingEditorView(viewModel: previewEditorViewModel(for: food))
}

@MainActor
private func previewEditorViewModel(for food: CatalogFood) -> FoodServingsViewModel {
    let viewModel = FoodServingsViewModel(
        food: food,
        service: previewFoodService(for: food),
        coordinator: nil
    )
    viewModel.startAdding()
    return viewModel
}
