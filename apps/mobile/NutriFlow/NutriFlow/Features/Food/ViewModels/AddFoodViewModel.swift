import Foundation
import Observation
import SwiftUI
import UIKit
import SwiftUI
import PhotosUI

enum AddFoodState {
    case idle
    case saving
    case uploading
    case error(AppError)
}

/// Local portion collected in the add-food form; attached to the created
/// personal food after the diary entry is saved.
struct DraftServing: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let grams: Double
}

enum DraftServingAddResult {
    case added
    case invalidName
    case invalidAmount
    case duplicateName
}

@Observable
@MainActor
final class AddFoodViewModel: Identifiable {
    var state: AddFoodState = .idle

    var name: String = ""
    var grams: String = ""
    var calories: String = ""
    var protein: String = ""
    var fat: String = ""
    var carbs: String = ""
    var fieldErrors = FormFieldErrors()

    var categories: [FoodCategory] = []
    var categoriesError: AppError?
    var categoryMutationError: AppError?
    var categoryNameError: LocalizedStringResource?
    var isLoadingCategories = false
    var selectedCategory: FoodCategory?
    var photosItem: PhotosPickerItem?
    var selectedImageData: Data?

    var popularFoods: [CatalogFood] = []
    var isLoadingPopular = false
    var popularError: AppError?

    var draftServings: [DraftServing] = []

    @ObservationIgnored private var createdFoodId: String?
    @ObservationIgnored private let service: FoodServiceProtocol
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    @ObservationIgnored private let prefsStore = PreferencesStore.shared
    @ObservationIgnored private var uploadedImageUrl: String?
    @ObservationIgnored private let todayFoodVM: TodayFoodViewModel

    var gramsLabel: LocalizedStringResource {
        prefsStore.preferredUnits.weight == .imperial ? "Ounces" : "Grams"
    }

    var caloriesLabel: LocalizedStringResource {
        "Calories (\(UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits)))"
    }

    var macroUnit: String {
        prefsStore.preferredUnits.weight == .imperial ? UnitConversion.localizedUnitLabel("oz", locale: AppLocale.current) : UnitConversion.localizedUnitLabel("g", locale: AppLocale.current)
    }

    func makePersonalServingsViewModel() -> PersonalServingsViewModel {
        PersonalServingsViewModel(service: service, coordinator: coordinator)
    }

    var proteinLabel: LocalizedStringResource { "Protein (\(macroUnit))" }
    var fatLabel: LocalizedStringResource { "Fat (\(macroUnit))" }
    var carbsLabel: LocalizedStringResource { "Carbs (\(macroUnit))" }

    private var foodDisplayFractionDigits: Int {
        prefsStore.preferredUnits.weight == .imperial ? 3 : UnitConversion.nutritionFractionDigits
    }

    private let portionInputFractionDigits = UnitConversion.portionFractionDigits

    private func toGrams(_ text: String) -> Double? {
        let valueText = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard UnitConversion.isValidNutritionInput(
            valueText,
            maximumFractionDigits: portionInputFractionDigits
        ),
              let value = UnitConversion.parseDecimal(valueText),
              value > 0 else {
            return nil
        }

        return UnitConversion.grams(
            fromDisplay: value,
            baseUnit: "g",
            preferred: prefsStore.preferredUnits
        )
    }

    private func validatedAmount(
        _ text: String,
        field: String,
        required: Bool,
        requiresPositiveValue: Bool = true,
        maximumFractionDigits: Int = UnitConversion.nutritionFractionDigits
    ) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !value.isEmpty else {
            if required {
                fieldErrors.set(FormErrorMapper.message(for: FieldErrorCode.required.rawValue), for: field)
            }
            return nil
        }

        guard UnitConversion.isValidNutritionInput(value, maximumFractionDigits: maximumFractionDigits),
              let decimal = UnitConversion.parseDecimal(value),
              requiresPositiveValue ? decimal > 0 : decimal >= 0 else {
            fieldErrors.set("Enter a valid number with the supported precision.", for: field)
            return nil
        }

        return decimal
    }

    var gramsValue: Double? {
        UnitConversion.parseDecimal(grams)
    }

    var caloriesValue: Double? {
        UnitConversion.parseDecimal(calories)
    }

    var isFormValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && UnitConversion.isValidNutritionInput(
                grams,
                maximumFractionDigits: portionInputFractionDigits
            )
            && (gramsValue ?? 0) > 0
            && UnitConversion.isValidNutritionInput(calories)
            && (caloriesValue ?? -1) >= 0
    }

    var isBusy: Bool {
        switch state {
        case .saving, .uploading: return true
        default: return false
        }
    }

    init(service: FoodServiceProtocol, coordinator: AppCoordinator?, analyticsTracker: AnalyticsTracking? = nil, todayFoodVM: TodayFoodViewModel) {
        print("AddFoodViewModel init")
        self.service = service
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker
        self.todayFoodVM = todayFoodVM
    }

    deinit { print("AddFoodViewModel deinit") }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "add_food"))
    }

    func loadCategories() async {
        guard categories.isEmpty, !isLoadingCategories else { return }

        isLoadingCategories = true
        defer { isLoadingCategories = false }
        categoriesError = nil
        do {
            categories = try await service.getCategories()
        } catch {
            let mapped = ErrorMapper.map(error)
            categoriesError = mapped == .cancelled ? nil : mapped
        }
    }

    func retryCategories() {
        Task { await loadCategories() }
    }

    func reloadCategories() async {
        isLoadingCategories = true
        defer { isLoadingCategories = false }
        categoriesError = nil

        do {
            categories = try await service.getCategories()
        } catch {
            let mapped = ErrorMapper.map(error)
            categoriesError = mapped == .cancelled ? nil : mapped
        }
    }

    func refreshAfterCategoryChange() async {
        await reloadCategories()
        await todayFoodVM.loadToday(forceNetwork: true)
    }

    func makeCategoryFoodsViewModel(
        for category: FoodCategory
    ) -> CategoryFoodsViewModel {
        CategoryFoodsViewModel(category: category, service: service, coordinator: coordinator, analyticsTracker: analyticsTracker)
    }

    func makeAllPersonalDishesViewModel() -> CategoryFoodsViewModel {
        CategoryFoodsViewModel(categoryID: nil, service: service, coordinator: coordinator, analyticsTracker: analyticsTracker)
    }

    func createCategory(named name: String, icon: String? = nil, color: String? = nil) async -> FoodCategory? {
        let normalizedName = normalizedCategoryName(name)
        guard !normalizedName.isEmpty else { return nil }
        categoryMutationError = nil
        categoryNameError = nil

        do {
            let category = try await service.createCategory(name: normalizedName, icon: icon, color: color)
            categories.append(category)
            categories.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            selectedCategory = category
            return category
        } catch {
            // The first request may have completed even when its response was lost.
            // Reconcile a duplicate conflict with the authoritative server list.
            if isAlreadyExists(error) {
                await reloadCategories()
                if let category = categories.first(where: {
                    normalizedCategoryName($0.name).caseInsensitiveCompare(normalizedName) == .orderedSame
                }) {
                    selectedCategory = category
                    return category
                }
            }

            applyCategoryMutationError(error)
            return nil
        }
    }

    func clearCategoryNameError() {
        categoryNameError = nil
    }

    private func normalizedCategoryName(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private func isAlreadyExists(_ error: Error) -> Bool {
        (error as? any AppErrorConvertible)?.fieldErrors.contains {
            $0.field == "name" && $0.code.uppercased() == FieldErrorCode.alreadyExists.rawValue
        } == true
    }

    private func applyCategoryMutationError(_ error: Error) {
        switch ErrorHandler.handle(error, supportedFields: ["name"]) {
        case .fieldErrors(let errors):
            categoryNameError = errors["name"]
        case .general(let appError):
            if appError == .unauthorized || appError == .sessionExpired {
                coordinator?.goToAuth()
                return
            }
            categoryMutationError = appError
        }
    }

    func updateCategory(_ category: FoodCategory, name: String, icon: String?, color: String?) async -> Bool {
        guard category.isPersonal else { return false }
        let trimmedName = normalizedCategoryName(name)
        guard !trimmedName.isEmpty else { return false }
        categoryMutationError = nil
        categoryNameError = nil

        do {
            let updated = try await service.updateCategory(id: category.id, name: trimmedName, icon: icon, color: color)
            guard let index = categories.firstIndex(where: { $0.id == updated.id }) else { return false }

            // A category PATCH only changes metadata - the food count cannot
            // change - and older backends omit the computed field entirely.
            let merged = FoodCategory(
                id: updated.id,
                name: updated.name,
                icon: updated.icon,
                color: updated.color,
                createdBy: updated.createdBy,
                createdAt: updated.createdAt,
                foodCount: category.foodCount
            )
            categories[index] = merged
            categories.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if selectedCategory?.id == updated.id { selectedCategory = merged }
            return true
        } catch {
            applyCategoryMutationError(error)
            return false
        }
    }

    func deleteCategory(_ category: FoodCategory) async -> Bool {
        guard category.isPersonal else { return false }
        categoryMutationError = nil

        do {
            try await service.deleteCategory(id: category.id)
            if selectedCategory?.id == category.id {
                selectedCategory = nil
            }

            // Deleting a category returns its foods to the uncategorized pool.
            // Reload the server-derived counters so every remaining category stays in sync.
            await refreshAfterCategoryChange()
            return true
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped == .notFound {
                if selectedCategory?.id == category.id { selectedCategory = nil }
                await refreshAfterCategoryChange()
                return true
            }
            if mapped == .unauthorized || mapped == .sessionExpired {
                coordinator?.goToAuth()
                return false
            }
            categoryMutationError = mapped
            return false
        }
    }

    func loadPopular() async {
        guard !isLoadingPopular else { return }
        isLoadingPopular = true
        popularError = nil
        defer { isLoadingPopular = false }
        do {
            popularFoods = try await service.getPopularFood()
        } catch {
            let mapped = ErrorMapper.map(error)
            popularError = mapped == .cancelled ? nil : mapped
        }
    }

    func retryPopular() {
        Task { await loadPopular() }
    }

    /// Fields hold display-unit text while conversion to canonical happens at save
    /// time, so a unit change mid-edit would silently reinterpret what was typed.
    func convertUnits(from old: PreferredUnits, to new: PreferredUnits) {
        guard old != new else { return }
        grams = UnitConversion.convertWeightText(grams, from: old, to: new)
        calories = UnitConversion.convertEnergyText(calories, from: old, to: new)
        protein = UnitConversion.convertWeightText(protein, from: old, to: new)
        fat = UnitConversion.convertWeightText(fat, from: old, to: new)
        carbs = UnitConversion.convertWeightText(carbs, from: old, to: new)
    }

    /// Amounts are entered in the preferred unit; drafts store canonical
    /// grams so a unit switch mid-form cannot reinterpret them.
    func addDraftServing(name: String, amountText: String) -> DraftServingAddResult {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalidName }
        guard let grams = toGrams(amountText), grams <= 10_000 else { return .invalidAmount }
        guard !draftServings.contains(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) else { return .duplicateName }
        draftServings.append(DraftServing(name: trimmed, grams: grams))
        return .added
    }

    func removeDraftServing(id: UUID) {
        draftServings.removeAll { $0.id == id }
    }

    func formattedDraftServing(_ serving: DraftServing) -> String {
        UnitConversion.formatPortionAmount(
            grams: serving.grams,
            unit: "g",
            preferred: prefsStore.preferredUnits
        )
    }

    @discardableResult
    func createEntry() async -> Bool {
        guard !isBusy else { return false }

        fieldErrors.removeAll()

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fieldErrors.set(
                FormErrorMapper.message(for: FieldErrorCode.required.rawValue),
                for: "name"
            )
        }

        let gramsValue = toGrams(grams)
        let caloriesValue = validatedAmount(
            calories,
            field: "calories",
            required: true,
            requiresPositiveValue: false
        )
        let proteinValue = validatedAmount(
            protein,
            field: "protein",
            required: false,
            requiresPositiveValue: false,
            maximumFractionDigits: foodDisplayFractionDigits
        )
        let fatValue = validatedAmount(
            fat,
            field: "fat",
            required: false,
            requiresPositiveValue: false,
            maximumFractionDigits: foodDisplayFractionDigits
        )
        let carbsValue = validatedAmount(
            carbs,
            field: "carbs",
            required: false,
            requiresPositiveValue: false,
            maximumFractionDigits: foodDisplayFractionDigits
        )

        if gramsValue == nil {
            _ = validatedAmount(grams, field: "grams", required: true)
        }

        guard fieldErrors.isEmpty,
              let gramsValue,
              let caloriesValue else {
            state = .idle
            return false
        }

        let caloriesInKcal = UnitConversion.roundedForNutritionStorage(
            UnitConversion.energyToKcal(caloriesValue, preferred: prefsStore.preferredUnits)
        )

        // The first successful save creates the personal food row; portions
        // attach to that food id, so a retry after a serving failure must
        // neither create a second diary entry nor resend attached drafts.
        if createdFoodId == nil {
            state = .uploading

            var imageUrl: String? = uploadedImageUrl
            if imageUrl == nil, let data = selectedImageData {
                do {
                    imageUrl = try await service.uploadImage(data)
                    uploadedImageUrl = imageUrl
                } catch {
                    handle(error)
                    return false
                }
            }

            state = .saving

            do {
                let created = try await service.createFoodEntry(
                    name: name,
                    calories: caloriesInKcal,
                    protein: proteinValue.flatMap { _ in
                        UnitConversion.macroGrams(fromDisplay: protein, preferred: prefsStore.preferredUnits)
                            .map(UnitConversion.roundedForNutritionStorage)
                    },
                    fat: fatValue.flatMap { _ in
                        UnitConversion.macroGrams(fromDisplay: fat, preferred: prefsStore.preferredUnits)
                            .map(UnitConversion.roundedForNutritionStorage)
                    },
                    carbs: carbsValue.flatMap { _ in
                        UnitConversion.macroGrams(fromDisplay: carbs, preferred: prefsStore.preferredUnits)
                            .map(UnitConversion.roundedForNutritionStorage)
                    },
                    foodId: nil,
                    grams: gramsValue,
                    unit: "g",
                    categoryName: selectedCategory?.name,
                    categoryId: selectedCategory?.id,
                    createPersonalFood: true,
                    updatePersonalFood: false,
                    imageUrl: imageUrl,
                    barcode: nil,
                    date: nil
                )
                guard let foodId = created.foodId else {
                    state = .error(.unknown)
                    return false
                }
                createdFoodId = foodId
            } catch {
                handle(error)
                return false
            }
        }

        guard let createdFoodId else {
            state = .error(.unknown)
            return false
        }

        // A same-name personal food may already carry portions (reuse/fork on
        // create). Drop matching drafts instead of failing the save on a
        // name conflict — the desired end state already exists on the food.
        if !draftServings.isEmpty,
           let existing = try? await service.getFoodById(createdFoodId) {
            let existingNames = Set((existing.servings ?? []).map { $0.name.lowercased() })
            draftServings.removeAll { existingNames.contains($0.name.lowercased()) }
        }

        for draft in draftServings {
            do {
                _ = try await service.createServing(
                    foodID: createdFoodId,
                    name: draft.name,
                    grams: draft.grams
                )
                draftServings.removeAll { $0.id == draft.id }
            } catch {
                handle(error)
                return false
            }
        }

        await todayFoodVM.reloadAfterMutation()
        todayFoodVM.notifyDataMutated()
        await refreshAfterCategoryChange()

        clearForm()
        state = .idle
        return true
    }

    func clearFieldError(_ field: String) {
        let numericText: String? = switch field {
        case "grams": grams
        case "calories": calories
        case "protein": protein
        case "fat": fat
        case "carbs": carbs
        default: nil
        }

        if let numericText,
           !numericText.isEmpty,
           (!UnitConversion.isValidNutritionInput(
                numericText,
                maximumFractionDigits: field == "grams"
                    ? portionInputFractionDigits
                    : (field == "calories"
                        ? UnitConversion.nutritionFractionDigits
                        : foodDisplayFractionDigits)
            ) || (field == "grams"
                ? (UnitConversion.parseDecimal(numericText) ?? 0) <= 0
                : (UnitConversion.parseDecimal(numericText) ?? 0) < 0)) {
            fieldErrors.set("Enter a valid number with the supported precision.", for: field)
        } else {
            fieldErrors.clear(field)
        }

        if case .error = state {
            state = .idle
        }
    }

    func loadImage(_ item: PhotosPickerItem?) {
        uploadedImageUrl = nil
        guard let item else {
            selectedImageData = nil
            return
        }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self) else { return }
            let optimizedImageData = await Task.detached(priority: .userInitiated) {
                ImageCompressor.optimizedJPEGData(
                    data,
                    maxDimension: 800,
                    quality: 0.8
                )
            }.value
            guard !Task.isCancelled else { return }
            selectedImageData = optimizedImageData
        }
    }

    private func clearForm() {
        name = ""
        grams = ""
        calories = ""
        protein = ""
        fat = ""
        carbs = ""
        selectedCategory = nil
        uploadedImageUrl = nil
        photosItem = nil
        selectedImageData = nil
        draftServings = []
        createdFoodId = nil
    }
    
    private func handle(_ error: Error) {
        switch ErrorHandler.handle(
            error,
            supportedFields: ["name", "grams", "calories", "protein", "fat", "carbs"]
        ) {
        case .fieldErrors(let errors):
            fieldErrors = errors
            state = .idle

        case .general(let appError):
            fieldErrors.removeAll()

            if appError == .unauthorized {
                coordinator?.goToAuth()
            }

            state = appError == .cancelled ? .idle : .error(appError)
        }
    }
    
}
