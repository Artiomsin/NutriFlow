import Foundation
import Observation
import SwiftUI
import UIKit
import PhotosUI

/// Edits a personal food's base values: name, photo, category and the
/// per-100g nutrition. Unlike `EditFoodViewModel` (a diary entry), there is
/// no entry, grams or nutrition mode here — the fields on screen are the
/// product's own per-100g values, and saving patches only what changed.
/// Diary history is never touched: entries keep their saved snapshot and
/// the new base applies to future entries.
@Observable
@MainActor
final class EditPersonalFoodViewModel {
    enum SaveResult {
        case saved
        case failed
    }

    private struct InitialValues {
        let name: String
        let categoryId: String?
        let caloriesPer100g: Double
        let proteinPer100g: Double
        let fatPer100g: Double
        let carbsPer100g: Double
        let imageUrl: String?

        init(food: CatalogFood) {
            name = food.name
            categoryId = food.categoryId
            caloriesPer100g = food.caloriesPer100g
            proteinPer100g = food.proteinPer100g ?? 0
            fatPer100g = food.fatPer100g ?? 0
            carbsPer100g = food.carbsPer100g ?? 0
            imageUrl = food.imageUrl
        }
    }

    var food: CatalogFood

    var name: String
    var calories: String
    var protein: String
    var fat: String
    var carbs: String
    var fieldErrors = FormFieldErrors()

    var photosItem: PhotosPickerItem?
    var selectedImageData: Data?
    var selectedImage: UIImage? { selectedImageData.flatMap { UIImage(data: $0) } }
    var imageRemoved = false

    var isLoading = false
    var isDeleting = false
    var error: AppError?
    var categories: [FoodCategory] = []
    var categoriesError: AppError?
    var selectedCategoryId: String?

    var servings: [FoodServing] = []
    var isLoadingServings = false
    var servingsError: AppError?

    @ObservationIgnored private let foodService: FoodServiceProtocol
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    @ObservationIgnored private let prefsStore = PreferencesStore.shared
    @ObservationIgnored private var uploadedImageUrl: String?
    @ObservationIgnored private var initial: InitialValues
    @ObservationIgnored private var initialCaloriesText: String
    @ObservationIgnored private var initialProteinText: String
    @ObservationIgnored private var initialFatText: String
    @ObservationIgnored private var initialCarbsText: String
    @ObservationIgnored private var hasLoadedServings = false

    init(food: CatalogFood, foodService: FoodServiceProtocol, coordinator: AppCoordinator? = nil, analyticsTracker: AnalyticsTracking? = nil) {
        self.food = food
        self.foodService = foodService
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker

        let prefs = PreferencesStore.shared.preferredUnits
        let caloriesText = UnitConversion.formatEnergyValueText(kcal: food.caloriesPer100g, preferred: prefs)
        let proteinText = food.proteinPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        let fatText = food.fatPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        let carbsText = food.carbsPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""

        self.name = food.name
        self.calories = caloriesText
        self.protein = proteinText
        self.fat = fatText
        self.carbs = carbsText
        self.selectedCategoryId = food.categoryId
        self.servings = Self.sortedServings(food.servings ?? [])
        self.initial = InitialValues(food: food)
        self.initialCaloriesText = caloriesText
        self.initialProteinText = proteinText
        self.initialFatText = fatText
        self.initialCarbsText = carbsText
    }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "edit_personal_food"))
    }

    func loadInitialData() async {
        trackScreenView()

        async let categories: Void = loadCategories()
        async let servings: Void = loadServings()
        _ = await (categories, servings)
    }

    // MARK: - Labels

    var caloriesLabel: LocalizedStringResource {
        "Calories (\(UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits)))"
    }

    private var macroUnit: String {
        prefsStore.preferredUnits.weight == .imperial ? UnitConversion.localizedUnitLabel("oz", locale: AppLocale.current) : UnitConversion.localizedUnitLabel("g", locale: AppLocale.current)
    }

    var proteinLabel: LocalizedStringResource { "Protein (\(macroUnit))" }
    var fatLabel: LocalizedStringResource { "Fat (\(macroUnit))" }
    var carbsLabel: LocalizedStringResource { "Carbs (\(macroUnit))" }

    private var foodDisplayFractionDigits: Int {
        prefsStore.preferredUnits.weight == .imperial ? 3 : UnitConversion.nutritionFractionDigits
    }

    // MARK: - Dirty state

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isDirty: Bool {
        selectedImageData != nil
            || imageRemoved
            || trimmedName != initial.name
            || selectedCategoryId != initial.categoryId
            || calories != initialCaloriesText
            || protein != initialProteinText
            || fat != initialFatText
            || carbs != initialCarbsText
    }

    var canSave: Bool {
        isDirty && !trimmedName.isEmpty && !isLoading && !isDeleting
    }

    var selectedCategoryName: String? {
        guard let selectedCategoryId else { return nil }
        if let category = categories.first(where: { $0.id == selectedCategoryId }) {
            return category.name
        }
        return selectedCategoryId == initial.categoryId ? food.categoryName : nil
    }

    // MARK: - Categories

    func loadCategories() async {
        guard categories.isEmpty else { return }
        categoriesError = nil
        do {
            categories = try await foodService.getCategories()
        } catch {
            let mapped = ErrorMapper.map(error)
            categoriesError = mapped == .cancelled ? nil : mapped
        }
    }

    func retryCategories() {
        Task { await loadCategories() }
    }

    // MARK: - Servings

    var personalServingsCount: Int {
        servings.filter(\.isPersonal).count
    }

    func loadServings() async {
        guard !food.id.isEmpty, !hasLoadedServings, !isLoadingServings else {
            return
        }

        isLoadingServings = true
        servingsError = nil
        defer { isLoadingServings = false }

        do {
            let fresh = try await foodService.getFoodById(food.id)
            servings = Self.sortedServings(fresh.servings ?? [])
            food = foodWithServings(servings)
            hasLoadedServings = true
        } catch {
            let mapped = ErrorMapper.map(error)
            servingsError = mapped == .cancelled ? nil : mapped
        }
    }

    func retryLoadServings() {
        Task { await loadServings() }
    }

    func makeFoodServingsViewModel() -> FoodServingsViewModel? {
        guard !food.id.isEmpty else { return nil }

        return FoodServingsViewModel(
            food: food,
            service: foodService,
            coordinator: coordinator,
            analyticsTracker: analyticsTracker
        ) { [weak self] updated in
            guard let self else { return }
            self.servings = Self.sortedServings(updated)
            self.food = self.foodWithServings(self.servings)
        }
    }

    private func foodWithServings(_ servings: [FoodServing]) -> CatalogFood {
        CatalogFood(
            id: food.id,
            name: food.name,
            categoryId: food.categoryId,
            categoryName: food.categoryName,
            brand: food.brand,
            caloriesPer100g: food.caloriesPer100g,
            proteinPer100g: food.proteinPer100g,
            fatPer100g: food.fatPer100g,
            carbsPer100g: food.carbsPer100g,
            barcode: food.barcode,
            imageUrl: food.imageUrl,
            source: food.source,
            createdBy: food.createdBy,
            createdAt: food.createdAt,
            updatedAt: food.updatedAt,
            servings: servings,
            kind: food.kind,
            quantityMl: food.quantityMl
        )
    }

    private static func sortedServings(_ servings: [FoodServing]) -> [FoodServing] {
        servings.sorted {
            if $0.grams != $1.grams {
                return $0.grams < $1.grams
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: - Photo

    func loadImage(_ item: PhotosPickerItem?) {
        uploadedImageUrl = nil
        guard let item else {
            selectedImageData = nil
            return
        }
        imageRemoved = false
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self) else { return }
            let optimizedImageData = await Task.detached(priority: .userInitiated) {
                ImageCompressor.optimizedJPEGData(data)
            }.value
            guard !Task.isCancelled else { return }
            selectedImageData = optimizedImageData
        }
    }

    func removePhoto() {
        selectedImageData = nil
        photosItem = nil
        uploadedImageUrl = nil
        if initial.imageUrl != nil {
            imageRemoved = true
        }
    }

    // MARK: - Validation and conversion

    private func macroValidationMessage(for field: String) -> LocalizedStringResource {
        switch field {
        case "proteinPer100g": return "Protein: enter a valid number with supported precision."
        case "fatPer100g": return "Fat: enter a valid number with supported precision."
        case "carbsPer100g": return "Carbs: enter a valid number with supported precision."
        default: return "Value: enter a valid number with supported precision."
        }
    }

    private func validatedCaloriesPer100g() -> Double? {
        let text = calories.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else {
            fieldErrors.set(FormErrorMapper.message(for: FieldErrorCode.required.rawValue), for: "caloriesPer100g")
            return nil
        }

        guard UnitConversion.isValidNutritionInput(
                text,
                maximumFractionDigits: UnitConversion.nutritionFractionDigits
              ),
              let value = UnitConversion.parseDecimal(text),
              value >= 0 else {
            fieldErrors.set("Enter a valid number with the supported precision.", for: "caloriesPer100g")
            return nil
        }

        let kcal = UnitConversion.roundedForNutritionStorage(
            UnitConversion.energyToKcal(value, preferred: prefsStore.preferredUnits)
        )

        guard kcal <= 1000 else {
            fieldErrors.set("Calories per 100 g cannot exceed 1000.", for: "caloriesPer100g")
            return nil
        }

        return kcal
    }

    /// An emptied macro field means 0 per 100 g, not "leave unchanged":
    /// the field shows the current base value, so clearing it is an edit.
    private func validatedMacroPer100g(_ text: String, field: String) -> Double? {
        let valueText = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !valueText.isEmpty else { return 0 }

        guard UnitConversion.isValidNutritionInput(
                valueText,
                maximumFractionDigits: foodDisplayFractionDigits
              ),
              let grams = UnitConversion.macroGrams(fromDisplay: valueText, preferred: prefsStore.preferredUnits),
              grams >= 0 else {
            fieldErrors.set(macroValidationMessage(for: field), for: field)
            return nil
        }

        let canonical = UnitConversion.roundedForNutritionStorage(grams)

        guard canonical <= 100 else {
            fieldErrors.set("Value per 100 g cannot exceed 100.", for: field)
            return nil
        }

        return canonical
    }

    private func approximatelyEqual(_ lhs: Double, _ rhs: Double) -> Bool {
        abs(lhs - rhs) < 0.0001
    }

    func clearFieldError(_ field: String) {
        let text: String? = switch field {
        case "caloriesPer100g": calories
        case "proteinPer100g": protein
        case "fatPer100g": fat
        case "carbsPer100g": carbs
        default: nil
        }

        if let text,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !UnitConversion.isValidNutritionInput(
               text,
               maximumFractionDigits: field == "caloriesPer100g"
                   ? UnitConversion.nutritionFractionDigits
                   : foodDisplayFractionDigits
           ) || (UnitConversion.parseDecimal(text) ?? 0) < 0 {
            let message: LocalizedStringResource = field == "caloriesPer100g"
                ? "Enter a valid number with the supported precision."
                : macroValidationMessage(for: field)
            fieldErrors.set(message, for: field)
        } else {
            fieldErrors.clear(field)
        }

        error = nil
    }

    // MARK: - Save

    func save() async -> SaveResult {
        guard !isLoading, !isDeleting else { return .failed }

        fieldErrors.removeAll()

        if trimmedName.isEmpty {
            fieldErrors.set(FormErrorMapper.message(for: FieldErrorCode.required.rawValue), for: "name")
        }

        let caloriesValue = validatedCaloriesPer100g()
        let proteinValue = validatedMacroPer100g(protein, field: "proteinPer100g")
        let fatValue = validatedMacroPer100g(fat, field: "fatPer100g")
        let carbsValue = validatedMacroPer100g(carbs, field: "carbsPer100g")

        guard fieldErrors.isEmpty,
              let caloriesValue,
              let proteinValue,
              let fatValue,
              let carbsValue else {
            return .failed
        }

        error = nil
        isLoading = true
        defer { isLoading = false }

        do {
            var uploadedUrl: String? = uploadedImageUrl
            if uploadedUrl == nil, let data = selectedImageData {
                uploadedUrl = try await foodService.uploadImage(data)
                uploadedImageUrl = uploadedUrl
            }

            let categoryChanged = selectedCategoryId != initial.categoryId
            let imageChanged = imageRemoved || uploadedUrl != nil

            let request = UpdatePersonalFoodRequest(
                name: trimmedName != initial.name ? trimmedName : nil,
                categoryId: categoryChanged ? selectedCategoryId : nil,
                categoryChanged: categoryChanged,
                caloriesPer100g: approximatelyEqual(caloriesValue, initial.caloriesPer100g) ? nil : caloriesValue,
                proteinPer100g: approximatelyEqual(proteinValue, initial.proteinPer100g) ? nil : proteinValue,
                fatPer100g: approximatelyEqual(fatValue, initial.fatPer100g) ? nil : fatValue,
                carbsPer100g: approximatelyEqual(carbsValue, initial.carbsPer100g) ? nil : carbsValue,
                imageUrl: imageRemoved ? nil : uploadedUrl,
                imageChanged: imageChanged
            )

            let updated = try await foodService.updateFood(id: food.id, request: request)
            resetInitial(from: updated)

            return .saved
        } catch {
            handle(error)
            return .failed
        }
    }

    private func resetInitial(from updated: CatalogFood) {
        food = updated
        initial = InitialValues(food: updated)
        name = updated.name
        selectedCategoryId = updated.categoryId

        let prefs = prefsStore.preferredUnits
        calories = UnitConversion.formatEnergyValueText(kcal: updated.caloriesPer100g, preferred: prefs)
        protein = updated.proteinPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        fat = updated.fatPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        carbs = updated.carbsPer100g.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        initialCaloriesText = calories
        initialProteinText = protein
        initialFatText = fat
        initialCarbsText = carbs

        selectedImageData = nil
        photosItem = nil
        uploadedImageUrl = nil
        imageRemoved = false

        if let updatedServings = updated.servings {
            servings = Self.sortedServings(updatedServings)
        }
    }

    // MARK: - Delete

    /// Removes the food from "My Foods" only. Diary entries keep their
    /// saved snapshot; the server clears their food link.
    func deleteFood() async -> Bool {
        guard !isDeleting, !isLoading else { return false }

        error = nil
        isDeleting = true
        defer { isDeleting = false }

        do {
            try await foodService.deleteFood(id: food.id)
            return true
        } catch {
            // Already gone on another device: the local list converges.
            if ErrorMapper.map(error) == .notFound {
                return true
            }
            handle(error)
            return false
        }
    }

    func retrySave() {
        Task { _ = await save() }
    }

    private func handle(_ rawError: Error) {
        switch ErrorHandler.handle(
            rawError,
            supportedFields: ["name", "categoryId", "caloriesPer100g", "proteinPer100g", "fatPer100g", "carbsPer100g", "imageUrl"]
        ) {
        case .fieldErrors(let errors):
            fieldErrors = errors
            error = nil

        case .general(let appError):
            fieldErrors.removeAll()

            if appError == .unauthorized {
                coordinator?.goToAuth()
            }

            error = appError == .cancelled ? nil : appError
        }
    }
}
