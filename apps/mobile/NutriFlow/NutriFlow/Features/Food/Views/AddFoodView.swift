import SwiftUI
import PhotosUI
import Kingfisher

struct AddFoodView: View {
    let onSave: () -> Void
    let onScan: (() -> Void)?
    let onSearchCatalog: (() -> Void)?
    let onSelectPopular: ((CatalogFood) -> Void)?
    let onScanBarcode: (() -> Void)?

    @State private var viewModel: AddFoodViewModel
    @State private var prefsStore = PreferencesStore.shared

    private enum Field: Hashable {
        case name
        case grams
        case calories
        case protein
        case fat
        case carbs
    }

    @FocusState private var focusedField: Field?

    private var focusableFields: [Field] {
        [.name, .grams, .calories, .protein, .fat, .carbs]
    }

    @State private var isActive = true
    @State private var isManagingFood = false
    @State private var isAddingPortion = false

    init(onSave: @escaping () -> Void, viewModel: AddFoodViewModel, onSearchCatalog: (() -> Void)? = nil, onSelectPopular: ((CatalogFood) -> Void)? = nil, onScanBarcode: (() -> Void)? = nil, onScan: (() -> Void)? = nil) {
        self.onSave = onSave
        self.onSearchCatalog = onSearchCatalog
        self.onSelectPopular = onSelectPopular
        self.onScanBarcode = onScanBarcode
        self.onScan = onScan
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                searchCatalogButton
                if onScan != nil {
                        scanFoodButton
                    }
                if onScanBarcode != nil {
                    scanBarcodeButton
                }
                if !viewModel.popularFoods.isEmpty {
                    popularSection
                } else if viewModel.isLoadingPopular {
                    PopularFoodSkeletonSection()
                }
                if let popularError = viewModel.popularError {
                    ErrorView(error: popularError) { viewModel.retryPopular() }
                }
                photoPicker
                formSection
                if let categoriesError = viewModel.categoriesError {
                    ErrorView(error: categoriesError) { viewModel.retryCategories() }
                }
                categorySection()
                portionsSection
                saveSection
            }
            .dismissKeyboardOnTap(focus: $focusedField)
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.background.ignoresSafeArea())
        .navigationTitle("Add Food")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            viewModel.trackScreenView()
            await viewModel.loadCategories()
            await viewModel.loadPopular()
        }
        .onChange(of: viewModel.photosItem) { _, item in viewModel.loadImage(item) }
        .onChange(of: prefsStore.preferredUnits) { old, new in viewModel.convertUnits(from: old, to: new) }
        .sheet(isPresented: $isManagingFood) {
            FoodManagementView(viewModel: viewModel)
        }
        .sheet(isPresented: $isAddingPortion) {
            DraftPortionEditorView(viewModel: viewModel)
                .presentationDetents([.large])
        }
        .onAppear { isActive = true }
        .onDisappear { isActive = false; focusedField = nil }
    }

    private var popularSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Popular")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(viewModel.popularFoods) { food in
                        PopularCard(food: food, preferred: prefsStore.preferredUnits) {
                            onSelectPopular?(food)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var searchCatalogButton: some View {
        Button {
            onSearchCatalog?()
        } label: {
            HStack {
                Image(systemName: "magnifyingglass")
                Text("Search catalog")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
            }
            .padding(14)
            .appCardSurface()
        }
        .buttonStyle(.plain)
    }

    private var scanFoodButton: some View {
        Button {
            onScan?()
        } label: {
            HStack {
                Image(systemName: "camera.viewfinder")
                    .foregroundStyle(AppColors.accent)

                Text("Scan Food")
                    .foregroundStyle(AppColors.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(14)
            .appCardSurface()
        }
        .buttonStyle(.plain)
    }
    
    private var scanBarcodeButton: some View {
        Button {
            onScanBarcode?()
        } label: {
            HStack {
                Image(systemName: "barcode.viewfinder")
                Text("Scan barcode")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
            }
            .padding(14)
            .appCardSurface()
        }
        .buttonStyle(.plain)
    }

    private var photoPicker: some View {
        let imageData = viewModel.selectedImageData
        return PhotosPicker(selection: $viewModel.photosItem, matching: .images) {
            if let data = imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 250)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            } else {
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(AppColors.surfaceSecondary)
                    .frame(height: 250)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                                .foregroundColor(AppColors.accent)
                            Text("Add photo")
                                .font(.subheadline)
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }
            }
        }
    }

    private var formSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel("Details", icon: "square.and.pencil")
                AppTextField(
                    title: "Food name",
                    text: $viewModel.name,
                    submitLabel: .return,
                    focus: $focusedField,
                    focusValue: .name,
                    errorMessage: viewModel.fieldErrors["name"]
                ) {
                    keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                }
                .onChange(of: viewModel.name) { _, _ in
                    viewModel.clearFieldError("name")
                }

                AppTextField(
                    title: viewModel.gramsLabel,
                    text: $viewModel.grams,
                    keyboardType: .decimalPad,
                    submitLabel: .return,
                    focus: $focusedField,
                    focusValue: .grams,
                    errorMessage: viewModel.fieldErrors["grams"]
                ) {
                    keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                }
                .onChange(of: viewModel.grams) { _, _ in
                    viewModel.clearFieldError("grams")
                }

                AppTextField(
                    title: viewModel.caloriesLabel,
                    text: $viewModel.calories,
                    keyboardType: .decimalPad,
                    submitLabel: .return,
                    focus: $focusedField,
                    focusValue: .calories,
                    errorMessage: viewModel.fieldErrors["calories"]
                ) {
                    keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                }
                .onChange(of: viewModel.calories) { _, _ in
                    viewModel.clearFieldError("calories")
                }

                HStack(spacing: 12) {
                    AppTextField(
                        title: viewModel.proteinLabel,
                        text: $viewModel.protein,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .protein,
                        errorMessage: viewModel.fieldErrors["protein"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .onChange(of: viewModel.protein) { _, _ in
                        viewModel.clearFieldError("protein")
                    }

                    AppTextField(
                        title: viewModel.fatLabel,
                        text: $viewModel.fat,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .fat,
                        errorMessage: viewModel.fieldErrors["fat"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .onChange(of: viewModel.fat) { _, _ in
                        viewModel.clearFieldError("fat")
                    }

                    AppTextField(
                        title: viewModel.carbsLabel,
                        text: $viewModel.carbs,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .carbs,
                        errorMessage: viewModel.fieldErrors["carbs"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .onChange(of: viewModel.carbs) { _, _ in
                        viewModel.clearFieldError("carbs")
                    }
                }
            }
        }
    }

    private func categorySection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Category", icon: "tag.fill")
                Menu {
                    Button("None") { viewModel.selectedCategory = nil }

                    Section("My Categories") {
                        ForEach(viewModel.categories.filter(\.isPersonal)) { category in
                            Button {
                                viewModel.selectedCategory = category
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }

                    Section("System Categories") {
                        ForEach(viewModel.categories.filter { !$0.isPersonal }) { category in
                            Button {
                                viewModel.selectedCategory = category
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }

                    Divider()
                    Button("Manage Food") { isManagingFood = true }
                } label: {
                    HStack {
                        Text(viewModel.selectedCategory?.name ?? "Select category")
                            .foregroundColor(viewModel.selectedCategory == nil ? AppColors.textTertiary : AppColors.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption)
                            .foregroundColor(AppColors.textTertiary)
                    }
                    .padding(14)
                    .background(AppColors.surfaceSecondary)
                    .cornerRadius(AppRadius.medium)
                }
            }
        }
    }

    private func sectionLabel(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(AppColors.accent)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textPrimary)
        }
    }

    private var portionsSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    sectionLabel("Preset Portions", icon: "list.bullet.rectangle")

                    Spacer()

                    Button {
                        isAddingPortion = true
                    } label: {
                        Label("Add portion", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColors.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppColors.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text("New portions are attached to the food when you save.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.draftServings.isEmpty {
                    Text("No preset portions yet. Add familiar portions so you can fill the weight faster next time.")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(viewModel.draftServings) { draft in
                        HStack(spacing: 10) {
                            Text(draft.name)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(AppColors.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 8)

                            Text(viewModel.formattedDraftServing(draft))
                                .font(.footnote)
                                .foregroundStyle(AppColors.textSecondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            Button(role: .destructive) {
                                viewModel.removeDraftServing(id: draft.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.footnote)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var saveSection: some View {
        VStack(spacing: 12) {
            if case .error(let error) = viewModel.state {
                ErrorView(error: error) { submit() }
            }
            saveButton
        }
    }

    private var saveButton: some View {
        Button {
            submit()
        } label: {
            if viewModel.isBusy {
                ProgressView().tint(AppColors.accentOnPrimary)
            } else {
                Text("Save")
                    .font(.headline)
                    .foregroundColor(AppColors.accentOnPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(canSave ? AppColors.accent : AppColors.accent.opacity(0.3))
        .cornerRadius(AppRadius.medium)
        .disabled(!canSave)
    }

    private var canSave: Bool {
        viewModel.isFormValid && !viewModel.isBusy
    }

    private func submit() {
        focusedField = nil
        Task {
            guard await viewModel.createEntry() else { return }
            if isActive { onSave() }
        }
    }

}

/// Collects one draft portion for the add-food form. Drafts live only in
/// the view model until the food is saved and attach to the created food.
private struct DraftPortionEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: AddFoodViewModel

    @State private var name = ""
    @State private var amountText = ""
    @State private var errorText: LocalizedStringResource?

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case amount
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Centered heading in content instead of the navigation title:
                // the bar title centers between the unequal Cancel/Save
                // capsules and looks off-center (worse in Russian).
                Text("Add Portion")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 20)

                AppCard {
                    VStack(alignment: .leading, spacing: 14) {
                        AppTextField(
                            title: "Name",
                            text: $name,
                            submitLabel: .next,
                            focus: $focusedField,
                            focusValue: .name
                        ) {
                            focusedField = .amount
                        }

                        AppTextField(
                            title: viewModel.gramsLabel,
                            text: $amountText,
                            keyboardType: .decimalPad,
                            submitLabel: .done,
                            focus: $focusedField,
                            focusValue: .amount
                        ) {
                            focusedField = nil
                        }

                        if let errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(AppColors.error)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppColors.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            // No autofocus on appear: the keyboard over the sheet animation
            // makes the content jump (same fix as PersonalServingEditorView).
        }
    }

    private func save() {
        switch viewModel.addDraftServing(name: name, amountText: amountText) {
        case .added:
            dismiss()
        case .invalidName:
            errorText = FormErrorMapper.message(for: FieldErrorCode.required.rawValue)
        case .invalidAmount:
            errorText = FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue)
        case .duplicateName:
            errorText = "A portion with this name already exists."
        }
    }
}

private struct PopularCard: View {
    let food: CatalogFood
    let preferred: PreferredUnits
    let onTap: () -> Void

    private var hasCategory: Bool {
        guard let category = food.categoryName else { return false }
        return !category.isEmpty && category != "NOT A BRANDED ITEM"
    }

    private var hasImage: Bool {
        food.imageUrl.flatMap(URL.init(string:)) != nil
    }

    private var primaryTextColor: Color {
        hasImage ? .white : AppColors.textPrimary
    }

    private var secondaryTextColor: Color {
        hasImage ? .white.opacity(0.9) : AppColors.textSecondary
    }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottom) {
                imageView
                    .frame(width: 175, height: 205)
                    .overlay {
                        if hasImage {
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.6)],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                        }
                    }

                VStack(alignment: .leading, spacing: 6) {
                    Text(food.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(primaryTextColor)
                        .lineLimit(2)

                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9))
                        Text(UnitConversion.formatEnergyValueText(kcal: food.caloriesPer100g, preferred: preferred))
                            .font(.system(size: 12, weight: .bold))
                        Text("\(UnitConversion.formatEnergyUnit(preferred: preferred)) / 100 g")
                            .font(.system(size: 9))
                        Spacer()
                    }
                    .foregroundColor(secondaryTextColor)

                    HStack(spacing: 4) {
                        macroPill(color: Color(red: 0.4, green: 0.72, blue: 1.0), label: "P", grams: food.proteinPer100g)
                        macroPill(color: Color(red: 1.0, green: 0.6, blue: 0.3), label: "F", grams: food.fatPer100g)
                        macroPill(color: Color(red: 0.5, green: 0.85, blue: 0.55), label: "C", grams: food.carbsPer100g)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    hasImage ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(AppColors.surfaceElevated),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .padding(10)
            }
            .frame(width: 175, height: 205)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
            .overlay(alignment: .topLeading) {
                if hasCategory {
                    Text((food.categoryName ?? "").uppercased())
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.6)
                        .foregroundColor(AppColors.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppColors.surface.opacity(0.88), in: Capsule())
                        .padding(10)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var imageView: some View {
        ZStack {
            FoodImagePlaceholder(
                cornerRadius: 0,
                iconSize: 30,
                usesTintedBackground: true
            )
            if let url = food.imageUrl.flatMap(ImageURLResolver.resolve) {
                NutriflowImage(url: url)
            }
        }
        .clipped()
    }

    private func macroPill(color: Color, label: String, grams: Double?) -> some View {
        let unit = preferred.weight == .imperial ? UnitConversion.localizedUnitLabel("oz", locale: AppLocale.current) : UnitConversion.localizedUnitLabel("g", locale: AppLocale.current)
        return HStack(spacing: 2) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(color)
            Text("\(UnitConversion.macroDisplay(grams: grams ?? 0, preferred: preferred)) \(unit)")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(hasImage ? .white.opacity(0.95) : AppColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(color.opacity(hasImage ? 0.25 : 0.14), in: Capsule())
    }
}

#Preview("Add Food") {
    AddFoodPreview()
}

private struct AddFoodPreview: View {
    private let container: AppDependencyContainer

    @State private var coordinator: AppCoordinator
    @State private var viewModel: AddFoodViewModel

    init() {
        let container = AppDependencyContainer()
        let coordinator = AppCoordinator(container: container)

        self.container = container

        _coordinator = State(initialValue: coordinator)
        _viewModel = State(
            initialValue: AddFoodViewModel(
                service: MockFoodService(),
                coordinator: coordinator,
                todayFoodVM: TodayFoodViewModel(
                    service: MockFoodService(),
                    coordinator: coordinator
                )
            )
        )
    }

    var body: some View {
        NavigationStack {
            AddFoodView(
                onSave: {},
                viewModel: viewModel,
                // Shown for layout preview only; scanning needs a real camera.
                onScanBarcode: {},
                onScan: {}
            )
        }
    }
}
