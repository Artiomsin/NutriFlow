import SwiftUI
import UIKit
import Kingfisher
import PhotosUI

/// Edits a personal food from "My Foods": name, photo, category and the
/// per-100g nutrition base. This is the product itself, not a diary entry —
/// saving never rewrites entries already logged.
struct EditPersonalFoodView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: EditPersonalFoodViewModel
    let onSave: () async -> Void

    private enum Field: Hashable {
        case name
        case calories
        case protein
        case fat
        case carbs
    }

    @FocusState private var focusedField: Field?

    private var focusableFields: [Field] {
        [.name, .calories, .protein, .fat, .carbs]
    }

    @State private var isManagingServings = false
    @State private var isConfirmingDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    photoSection()
                    nameSection()
                    nutritionSection()
                    portionsSection()

                    if let categoriesError = viewModel.categoriesError {
                        ErrorView(error: categoriesError) { viewModel.retryCategories() }
                    }

                    categorySection()

                    if let error = viewModel.error {
                        ErrorView(error: error) { viewModel.retrySave() }
                    }

                    saveButton()
                    deleteButton()
                }
                .dismissKeyboardOnTap(focus: $focusedField)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppColors.background.ignoresSafeArea())
            .navigationTitle("Edit Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { focusedField = nil; dismiss() }
                        .foregroundStyle(AppColors.accent)
                }
            }
            .task {
                await viewModel.loadInitialData()
            }
            .onChange(of: viewModel.photosItem) { _, item in viewModel.loadImage(item) }
            .onChange(of: viewModel.name) { _, _ in
                viewModel.clearFieldError("name")
            }
            .onDisappear { focusedField = nil }
            .sheet(isPresented: $isManagingServings) {
                if let servingsViewModel = viewModel.makeFoodServingsViewModel() {
                    FoodServingsView(viewModel: servingsViewModel)
                        .presentationDetents([.large])
                }
            }
        }
        .tint(AppColors.accent)
    }

    init(viewModel: EditPersonalFoodViewModel, onSave: @escaping () async -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSave = onSave
    }

    private var hasPhoto: Bool {
        viewModel.selectedImage != nil
            || (!viewModel.imageRemoved && viewModel.food.imageUrl != nil)
    }

    private func photoSection() -> some View {
        let selectedImage = viewModel.selectedImage
        let imageURL = viewModel.imageRemoved ? nil : viewModel.food.imageUrl

        return VStack(spacing: 12) {
            sectionLabel("Photo", icon: "camera.fill")

            PhotosPicker(selection: $viewModel.photosItem, matching: .images) {
                PersonalFoodPhotoContent(
                    image: selectedImage,
                    imageUrl: imageURL
                )
            }
            .frame(height: 180)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            .accessibilityLabel("Photo")
            .accessibilityHint("Tap to change photo")

            if hasPhoto {
                Button(role: .destructive) {
                    viewModel.removePhoto()
                } label: {
                    Label("Remove photo", systemImage: "trash")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Removes the current photo when you save")
            }
        }
    }

    private func nameSection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel("Food", icon: "fork.knife")
                AppTextField(
                    title: "Name",
                    text: $viewModel.name,
                    submitLabel: .return,
                    focus: $focusedField,
                    focusValue: .name,
                    errorMessage: viewModel.fieldErrors["name"]
                ) {
                    keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                }
                .accessibilityLabel("Name")
            }
        }
    }

    private func nutritionSection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel("Nutritional value per 100 g", icon: "chart.pie.fill")

                Text("Changes apply to new entries. Entries already logged keep their saved values.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                AppTextField(
                    title: viewModel.caloriesLabel,
                    text: $viewModel.calories,
                    keyboardType: .decimalPad,
                    submitLabel: .return,
                    focus: $focusedField,
                    focusValue: .calories,
                    errorMessage: viewModel.fieldErrors["caloriesPer100g"]
                ) {
                    keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                }
                .accessibilityLabel(Text(viewModel.caloriesLabel))
                .onChange(of: viewModel.calories) { _, _ in
                    viewModel.clearFieldError("caloriesPer100g")
                }

                HStack(spacing: 12) {
                    AppTextField(
                        title: viewModel.proteinLabel,
                        text: $viewModel.protein,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .protein,
                        errorMessage: viewModel.fieldErrors["proteinPer100g"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .accessibilityLabel(Text(viewModel.proteinLabel))
                    .onChange(of: viewModel.protein) { _, _ in
                        viewModel.clearFieldError("proteinPer100g")
                    }

                    AppTextField(
                        title: viewModel.fatLabel,
                        text: $viewModel.fat,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .fat,
                        errorMessage: viewModel.fieldErrors["fatPer100g"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .accessibilityLabel(Text(viewModel.fatLabel))
                    .onChange(of: viewModel.fat) { _, _ in
                        viewModel.clearFieldError("fatPer100g")
                    }

                    AppTextField(
                        title: viewModel.carbsLabel,
                        text: $viewModel.carbs,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .carbs,
                        errorMessage: viewModel.fieldErrors["carbsPer100g"]
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .accessibilityLabel(Text(viewModel.carbsLabel))
                    .onChange(of: viewModel.carbs) { _, _ in
                        viewModel.clearFieldError("carbsPer100g")
                    }
                }
            }
        }
    }

    private func portionsSection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    sectionLabel("My Portions", icon: "list.bullet.rectangle")

                    Spacer()

                    if !viewModel.food.id.isEmpty {
                        Button {
                            isManagingServings = true
                        } label: {
                            Label("Configure", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(AppColors.accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if viewModel.isLoadingServings && viewModel.servings.isEmpty {
                    ServingPresetRowsSkeleton()
                        .padding(.vertical, 8)
                } else if let servingsError = viewModel.servingsError {
                    ErrorView(error: servingsError) { viewModel.retryLoadServings() }
                } else {
                    Text("Portions: \(viewModel.personalServingsCount)")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                }
            }
        }
    }

    private func categorySection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Category", icon: "tag.fill")
                Menu {
                    Button("None") { viewModel.selectedCategoryId = nil }

                    Section("My Categories") {
                        ForEach(viewModel.categories.filter(\.isPersonal)) { category in
                            Button {
                                viewModel.selectedCategoryId = category.id
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }

                    Section("System Categories") {
                        ForEach(viewModel.categories.filter { !$0.isPersonal }) { category in
                            Button {
                                viewModel.selectedCategoryId = category.id
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }
                } label: {
                    HStack {
                        if let selectedCategoryName = viewModel.selectedCategoryName {
                            Text(selectedCategoryName)
                        } else {
                            Text("None")
                        }
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption)
                            .foregroundStyle(AppColors.textTertiary)
                    }
                    .foregroundStyle(AppColors.textPrimary)
                    .padding(14)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(.rect(cornerRadius: AppRadius.medium))
                }
                .accessibilityLabel("Category")
            }
        }
    }

    private func sectionLabel(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(AppColors.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
        }
    }

    private func saveButton() -> some View {
        Button(action: save) {
            HStack(spacing: 8) {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppColors.accentOnPrimary)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                    Text("Save Changes")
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
                in: RoundedRectangle(cornerRadius: AppRadius.medium)
            )
            .foregroundStyle(AppColors.accentOnPrimary)
            .shadow(color: AppColors.accent.opacity(0.3), radius: 12, y: 6)
        }
        .disabled(!viewModel.canSave)
        .opacity(viewModel.canSave ? 1 : 0.6)
    }

    private func deleteButton() -> some View {
        Button(role: .destructive) {
            isConfirmingDelete = true
        } label: {
            HStack(spacing: 8) {
                if viewModel.isDeleting {
                    ProgressView()
                } else {
                    Image(systemName: "trash")
                }
                Text("Delete from My Foods")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(AppColors.error)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isDeleting || viewModel.isLoading)
        .alert("Delete this food?", isPresented: $isConfirmingDelete) {
            Button("Delete from My Foods", role: .destructive) {
                deleteFood()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This food will be removed from My Foods. Entries already logged in your diary will stay unchanged.")
        }
    }

    private func save() {
        focusedField = nil
        Task {
            switch await viewModel.save() {
            case .saved:
                dismiss()
                await onSave()
            case .failed:
                break
            }
        }
    }

    private func deleteFood() {
        focusedField = nil
        Task {
            if await viewModel.deleteFood() {
                dismiss()
                await onSave()
            }
        }
    }
}

#Preview {
    let food = CatalogFood(
        id: "1",
        name: "Chicken Breast",
        categoryId: "system-protein",
        categoryName: "Protein",
        brand: nil,
        caloriesPer100g: 165,
        proteinPer100g: 31,
        fatPer100g: 4,
        carbsPer100g: 0,
        barcode: nil,
        imageUrl: nil,
        source: "user",
        createdBy: "1",
        createdAt: "",
        updatedAt: "",
        servings: [
            FoodServing(
                id: "user-1",
                foodId: "1",
                name: "1 breast",
                grams: 200,
                source: .user,
                createdBy: "1",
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
            )
        ]
    )

    EditPersonalFoodView(
        viewModel: EditPersonalFoodViewModel(
            food: food,
            foodService: MockFoodService(foodById: food)
        ),
        onSave: {}
    )
    .background(AppColors.background)
}

private struct PersonalFoodPhotoContent: View {
    let image: UIImage?
    let imageUrl: String?

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else if let url = imageUrl.flatMap(ImageURLResolver.resolve) {
            ZStack {
                photoPlaceholder
                NutriflowImage(url: url)
            }
        } else {
            photoPlaceholder
        }
    }

    private var photoPlaceholder: some View {
        RoundedRectangle(cornerRadius: AppRadius.medium)
            .fill(AppColors.surfaceSecondary)
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.title2)
                        .foregroundStyle(AppColors.accent)
                    Text("Tap to change photo")
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                }
            }
    }
}
