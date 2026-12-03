import SwiftUI
import UIKit
import Kingfisher
import PhotosUI

struct EditFoodView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: EditFoodViewModel
    let onSave: () async -> Void

    private enum Field: Hashable {
        case name
        case calories
        case protein
        case fat
        case carbs
        case grams
    }

    @FocusState private var focusedField: Field?

    private var focusableFields: [Field] {
        [.name, .calories, .protein, .fat, .carbs, .grams]
    }

    @State private var prefsStore = PreferencesStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    photoSection()
                    foodSection()
                    macrosSection()
                    servingSection()
                    if let categoriesError = viewModel.categoriesError {
                        ErrorView(error: categoriesError) { viewModel.retryCategories() }
                    }

                    if viewModel.source == "user" {
                        categorySection()
                    } else if viewModel.isCatalogFood {
                        readOnlyCategorySection()
                    }

                    if viewModel.showNameWarning {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.caption)
                            Text("Change the name to save")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.red)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity)
                        .background(.red.opacity(0.1))
                        .cornerRadius(AppRadius.medium)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if let error = viewModel.error {
                        ErrorView(error: error) { viewModel.retrySave() }
                    }

                    saveButton()
                }
                .dismissKeyboardOnTap(focus: $focusedField)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppColors.background.ignoresSafeArea())
            .animation(.easeInOut(duration: 0.25), value: viewModel.showNameWarning)
            .navigationTitle("Edit Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { focusedField = nil; dismiss() }
                        .foregroundColor(AppColors.accent)
                }
            }
            .task {
            viewModel.trackScreenView()
            await viewModel.loadCategories()
        }
            .onChange(of: viewModel.photosItem) { _, item in viewModel.loadImage(item) }
            .onChange(of: viewModel.grams) { _, newValue in
                viewModel.recalculateMacros(from: newValue)
                viewModel.clearFieldError("grams")
            }
            .onChange(of: viewModel.name) { _, _ in
                viewModel.showNameWarning = false
                viewModel.clearFieldError("name")
            }
            .onChange(of: viewModel.calories) { _, _ in
                viewModel.clearFieldError("calories")
            }
            .onChange(of: prefsStore.preferredUnits) { old, new in viewModel.convertUnits(from: old, to: new) }
            .onDisappear { focusedField = nil }
        }
        .tint(AppColors.accent)
    }

    init(viewModel: EditFoodViewModel, onSave: @escaping () async -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSave = onSave
    }

    private func photoSection() -> some View {
        let selectedImage = viewModel.selectedImage
        let imageUrl = viewModel.entry.imageUrl
        return VStack(spacing: 12) {
            sectionLabel("Photo", icon: "camera.fill")
            PhotosPicker(selection: $viewModel.photosItem, matching: .images) {
                PhotoSectionContent(image: selectedImage,  imageUrl: imageUrl)
            }
            .frame(height: 180)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
        }
    }

    private func foodSection() -> some View {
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
            }
        }
    }

    private func macrosSection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel("Macros", icon: "chart.pie.fill")

                HStack(spacing: 12) {
                    AppTextField(
                        title: viewModel.proteinLabel,
                        text: $viewModel.protein,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .protein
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
                        focusValue: .fat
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
                        focusValue: .carbs
                    ) {
                        keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                    }
                    .onChange(of: viewModel.carbs) { _, _ in
                        viewModel.clearFieldError("carbs")
                    }
                }

                let macroErrors = [
                    viewModel.fieldErrors["protein"],
                    viewModel.fieldErrors["fat"],
                    viewModel.fieldErrors["carbs"]
                ].compactMap { $0 }

                if !macroErrors.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(macroErrors.enumerated()), id: \.offset) { _, error in
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func servingSection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel("Serving", icon: "scalemass.fill")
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
            }
        }
    }

    private func categorySection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Category", icon: "tag.fill")
                Menu {
                    Button("None") { viewModel.selectedCategoryName = nil }

                    Section("My Categories") {
                        ForEach(viewModel.categories.filter(\.isPersonal)) { category in
                            Button {
                                viewModel.selectedCategoryName = category.name
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }

                    Section("System Categories") {
                        ForEach(viewModel.categories.filter { !$0.isPersonal }) { category in
                            Button {
                                viewModel.selectedCategoryName = category.name
                            } label: {
                                Label(category.name, systemImage: category.icon ?? "tag.fill")
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(viewModel.selectedCategoryName ?? viewModel.entry.categoryName ?? "Select category")
                            .foregroundColor(AppColors.textPrimary)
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

    private func readOnlyCategorySection() -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Category", icon: "tag.fill")

                HStack(spacing: 12) {
                    Image(systemName: categoryIcon)
                        .font(.title3)
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 40, height: 40)
                        .background(AppColors.accent.opacity(0.12))
                        .clipShape(.circle)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(viewModel.entry.categoryName ?? "No category")
                            .font(.body.weight(.medium))
                            .foregroundStyle(AppColors.textPrimary)
                        Text("System food category")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "lock.fill")
                        .foregroundStyle(AppColors.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(12)
                .background(AppColors.surfaceSecondary)
                .clipShape(.rect(cornerRadius: AppRadius.medium))

                Text("Categories for system foods are managed by Nutriflow and cannot be changed here.")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    private var categoryIcon: String {
        viewModel.categories.first { $0.name == viewModel.entry.categoryName }?.icon ?? "tag.fill"
    }

    private func sectionLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(AppColors.accent)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textPrimary)
        }
    }


    private func saveButton() -> some View {
        Button {
            save()
        } label: {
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
            .foregroundColor(AppColors.accentOnPrimary)
            .shadow(color: AppColors.accent.opacity(0.3), radius: 12, y: 6)
        }
        .disabled(viewModel.name.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isLoading)
        .opacity((viewModel.name.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isLoading) ? 0.6 : 1)
    }

    private func save() {
        focusedField = nil
        Task {
            guard await viewModel.save() else { return }
            dismiss()
            await onSave()
        }
    }
}

#Preview {
    EditFoodView(
        viewModel: EditFoodViewModel(
            entry: FoodEntry(
                id: "1",
                userId: "1",
                name: "Chicken Breast",
                calories: 165,
                protein: 31,
                fat: 4,
                carbs: 0,
                foodId: nil,
                grams: 200,
                unit: "g",
                categoryName: "Meat", 
                categoryIcon: "fork.knife",
                imageUrl: nil,
                createdAt: "2026-07-13T10:00:00Z",
                updatedAt: nil
            ),
            foodService: MockFoodService()
        ),
        onSave: {}
    )
    .background(AppColors.background)
    
}

private struct PhotoSectionContent: View {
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
                        .foregroundColor(AppColors.accent)
                    Text("Tap to change photo")
                        .font(.subheadline)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
    }
}
