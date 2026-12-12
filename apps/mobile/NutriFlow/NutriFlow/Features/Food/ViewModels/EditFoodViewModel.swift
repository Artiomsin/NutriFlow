import Foundation
import Observation
import UIKit
import SwiftUI
import PhotosUI

@Observable
@MainActor
final class EditFoodViewModel {
    enum SaveResult {
        case saved
        case needsPersonalFoodUpdateChoice
        case failed
    }

    let entry: FoodEntry
    private let foodService: FoodServiceProtocol
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    private let prefsStore = PreferencesStore.shared
    @ObservationIgnored private var uploadedImageUrl: String?

    var name: String
    var calories: String
    var protein: String
    var fat: String
    var carbs: String
    var grams: String
    var fieldErrors = FormFieldErrors()

    var photosItem: PhotosPickerItem?
    var selectedImageData: Data?
    var selectedImage: UIImage? { selectedImageData.flatMap { UIImage(data: $0) } }
    var isLoading = false
    var error: AppError?
    var categories: [FoodCategory] = []
    var categoriesError: AppError?
    var selectedCategoryName: String?
    var nutritionMode: FoodNutritionMode
    var catalogFood: CatalogFood?
    var servings: [FoodServing] = []
    var selectedServingID: String?
    var isLoadingServings = false
    var servingsError: AppError?
    @ObservationIgnored private var hasLoadedServings = false

    private struct NutritionValues {
        let calories: Double
        let protein: Double?
        let fat: Double?
        let carbs: Double?
    }

    var source: String? { entry.foodSource }

    var isCatalogFood: Bool {
        guard let source else { return false }
        return source != "user"
    }

    var displayUnit: String {
        UnitConversion.displayUnit(for: entry.unit, preferred: prefsStore.preferredUnits)
    }

    var gramsLabel: LocalizedStringResource {
        "Weight (\(displayUnit))"
    }

    var caloriesLabel: LocalizedStringResource {
        "Calories (\(UnitConversion.formatEnergyUnit(preferred: prefsStore.preferredUnits)))"
    }

    var macroUnit: String {
        prefsStore.preferredUnits.weight == .imperial ? UnitConversion.localizedUnitLabel("oz", locale: AppLocale.current) : UnitConversion.localizedUnitLabel("g", locale: AppLocale.current)
    }

    var proteinLabel: LocalizedStringResource { "Protein (\(macroUnit))" }
    var fatLabel: LocalizedStringResource { "Fat (\(macroUnit))" }
    var carbsLabel: LocalizedStringResource { "Carbs (\(macroUnit))" }

    init(entry: FoodEntry, foodService: FoodServiceProtocol, coordinator: AppCoordinator? = nil, analyticsTracker: AnalyticsTracking? = nil) {
        self.entry = entry
        self.foodService = foodService
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker
        self.name = entry.name
        let prefs = PreferencesStore.shared.preferredUnits
        self.calories = UnitConversion.formatEnergyValueText(kcal: entry.calories, preferred: prefs)
        self.protein = entry.protein.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        self.fat = entry.fat.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        self.carbs = entry.carbs.map { UnitConversion.macroDisplay(grams: $0, preferred: prefs) } ?? ""
        self.grams = entry.grams.map {
            let unit = UnitConversion.displayUnit(for: entry.unit, preferred: prefs)
            let value = UnitConversion.displayValue(fromGrams: $0, baseUnit: entry.unit, preferred: prefs)
            return UnitConversion.formatDisplayValue(value, displayUnit: unit)
        } ?? ""
        self.selectedCategoryName = entry.categoryName
        self.nutritionMode = entry.nutritionMode
    }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "edit_food"))
    }

    func loadInitialData() async {
        trackScreenView()

        async let categories: Void = loadCategories()
        async let servings: Void = loadServings()
        _ = await (categories, servings)
    }

    private var foodDisplayFractionDigits: Int {
        prefsStore.preferredUnits.weight == .imperial ? 3 : UnitConversion.nutritionFractionDigits
    }

    private let portionInputFractionDigits = UnitConversion.portionFractionDigits

    private var originalGramsText: String {
        guard let grams = entry.grams else { return "" }
        let value = UnitConversion.displayValue(
            fromGrams: grams,
            baseUnit: entry.unit,
            preferred: prefsStore.preferredUnits
        )
        return UnitConversion.formatDisplayValue(value, displayUnit: displayUnit)
    }

    private func toGrams(_ value: String) -> Double? {
        let valueText = value.trimmingCharacters(in: .whitespacesAndNewlines)

        // Metric gram display intentionally uses one decimal. Keep the persisted
        // value unless the person actually changes the displayed amount.
        if valueText == originalGramsText, let grams = entry.grams {
            return grams
        }

        guard UnitConversion.isValidNutritionInput(
            valueText,
            maximumFractionDigits: portionInputFractionDigits
        ),
              let displayValue = UnitConversion.parseDecimal(valueText),
              displayValue > 0 else {
            return nil
        }

        return UnitConversion.grams(
            fromDisplay: displayValue,
            baseUnit: entry.unit,
            preferred: prefsStore.preferredUnits
        )
    }

    private func macroValidationError(for field: String) -> LocalizedStringResource {
        switch field {
        case "protein": return "Protein: enter a valid number with supported precision."
        case "fat": return "Fat: enter a valid number with supported precision."
        case "carbs": return "Carbs: enter a valid number with supported precision."
        default: return "Value: enter a valid number with supported precision."
        }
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
            let message = ["protein", "fat", "carbs"].contains(field)
                ? macroValidationError(for: field)
                : "Enter a valid number with the supported precision."

            fieldErrors.set(message, for: field)
            return nil
        }

        return decimal
    }

    private func approximatelyEqual(_ lhs: Double?, _ rhs: Double?) -> Bool {
        switch (lhs, rhs) {
        case let (.some(lhs), .some(rhs)):
            abs(lhs - rhs) < 0.0001
        case (.none, .none):
            true
        default:
            false
        }
    }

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

    // MARK: - Preset portions

    var hasFoodForServings: Bool { entry.foodId != nil }

    var isManualNutrition: Bool { nutritionMode == .manual }

    /// A manual entry that still belongs to a dish can be returned to the
    /// catalog's per-100g values without losing its diary entry identity.
    var canUseCatalogNutrition: Bool {
        isManualNutrition && catalogFood != nil
    }

    /// Restores catalog nutrition for the current weight in the form. The
    /// entry is saved separately, so the person can review the values first.
    func useCatalogNutrition() {
        guard canUseCatalogNutrition else { return }
        guard let gramsInG = toGrams(grams), gramsInG > 0 else {
            _ = validatedAmount(grams, field: "grams", required: true)
            return
        }

        nutritionMode = .derived
        recalculateMacros(from: grams)
    }

    func loadServings() async {
        guard let foodID = entry.foodId,
              !hasLoadedServings,
              !isLoadingServings else {
            return
        }

        isLoadingServings = true
        servingsError = nil
        defer { isLoadingServings = false }

        do {
            let food = try await foodService.getFoodById(foodID)
            catalogFood = food
            servings = Self.sortedServings(food.servings ?? [])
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
        guard let catalogFood else { return nil }

        return FoodServingsViewModel(
            food: catalogFood,
            service: foodService,
            coordinator: coordinator,
            analyticsTracker: analyticsTracker
        ) { [weak self] updated in
            self?.servings = Self.sortedServings(updated)
        }
    }

    func formattedServingAmount(_ serving: FoodServing) -> String {
        UnitConversion.formatPortionAmount(
            grams: serving.grams,
            unit: "g",
            preferred: prefsStore.preferredUnits
        )
    }

    /// Tapping a preset fills the weight field and derives calories/macros from
    /// the linked dish, or from the entry's base nutrition for manual entries,
    /// mirroring a manual weight change.
    func selectPreset(_ serving: FoodServing) {
        guard selectedServingID != serving.id else {
            selectedServingID = nil
            return
        }

        let unit = UnitConversion.displayUnit(for: "g", preferred: prefsStore.preferredUnits)
        let value = UnitConversion.displayValue(
            fromGrams: serving.grams,
            baseUnit: "g",
            preferred: prefsStore.preferredUnits
        )
        let text = UnitConversion.formatDisplayValue(value, displayUnit: unit)

        selectedServingID = serving.id
        grams = text
        recalculateMacros(from: text)
    }

    private static func sortedServings(_ servings: [FoodServing]) -> [FoodServing] {
        servings.sorted {
            if $0.grams != $1.grams {
                return $0.grams < $1.grams
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func retrySave() {
        Task { _ = await save() }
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

            let message = ["protein", "fat", "carbs"].contains(field)
                ? macroValidationError(for: field)
                : "Enter a valid number with the supported precision."

            fieldErrors.set(message, for: field)
        } else {
            fieldErrors.clear(field)
        }

        error = nil
    }

    func save(updatePersonalFood: Bool? = nil) async -> SaveResult {
        guard !isLoading else { return .failed }

        fieldErrors.removeAll()

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fieldErrors.set(FormErrorMapper.message(for: FieldErrorCode.required.rawValue), for: "name")
        }

        let gramsInG = toGrams(grams)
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

        if gramsInG == nil {
            _ = validatedAmount(grams, field: "grams", required: true)
        }

        guard fieldErrors.isEmpty,
              let gramsInG,
              let caloriesValue else {
            return .failed
        }

        let caloriesInKcal = UnitConversion.roundedForNutritionStorage(
            UnitConversion.energyToKcal(caloriesValue, preferred: prefsStore.preferredUnits)
        )
        let proteinInGrams = proteinValue.flatMap { _ in
            UnitConversion.macroGrams(fromDisplay: protein, preferred: prefsStore.preferredUnits)
                .map(UnitConversion.roundedForNutritionStorage)
        }
        let fatInGrams = fatValue.flatMap { _ in
            UnitConversion.macroGrams(fromDisplay: fat, preferred: prefsStore.preferredUnits)
                .map(UnitConversion.roundedForNutritionStorage)
        }
        let carbsInGrams = carbsValue.flatMap { _ in
            UnitConversion.macroGrams(fromDisplay: carbs, preferred: prefsStore.preferredUnits)
                .map(UnitConversion.roundedForNutritionStorage)
        }
        let gramsChanged = !approximatelyEqual(gramsInG, entry.grams)
        let expectedDerivedNutrition = nutritionMode == .derived
            ? derivedNutrition(forGrams: gramsInG)
            : nil
        let usesDerivedNutrition = expectedDerivedNutrition.map {
            approximatelyEqual(caloriesInKcal, $0.calories) &&
                approximatelyEqual(proteinInGrams, $0.protein) &&
                approximatelyEqual(fatInGrams, $0.fat) &&
                approximatelyEqual(carbsInGrams, $0.carbs)
        } ?? false
        let nutritionWasEdited =
            !approximatelyEqual(caloriesInKcal, entry.calories) ||
            !approximatelyEqual(proteinInGrams, entry.protein) ||
            !approximatelyEqual(fatInGrams, entry.fat) ||
            !approximatelyEqual(carbsInGrams, entry.carbs)
        let needsPersonalFoodUpdateChoice =
            source == "user" &&
            nutritionWasEdited &&
            !usesDerivedNutrition
        guard !needsPersonalFoodUpdateChoice || updatePersonalFood != nil else {
            return .needsPersonalFoodUpdateChoice
        }
        let updatesPersonalFood = needsPersonalFoodUpdateChoice && updatePersonalFood == true
        let sendsManualNutrition =
            !usesDerivedNutrition && nutritionWasEdited && !updatesPersonalFood
        let sendsNutrition = sendsManualNutrition || updatesPersonalFood
        let nutritionModeToSend: FoodNutritionMode? = if updatesPersonalFood {
            .derived
        } else if sendsManualNutrition {
            .manual
        } else if nutritionMode != entry.nutritionMode {
            nutritionMode
        } else {
            nil
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryNameChanged = selectedCategoryName != entry.categoryName

        error = nil
        isLoading = true
        defer { isLoading = false }

        do {
            var imageUrl: String? = uploadedImageUrl
            if imageUrl == nil, let data = selectedImageData {
                imageUrl = try await foodService.uploadImage(data)
                uploadedImageUrl = imageUrl
            }

            try await foodService.updateFoodEntry(
                id: entry.id,
                name: trimmedName == entry.name ? nil : trimmedName,
                calories: sendsNutrition ? caloriesInKcal : nil,
                protein: sendsNutrition ? proteinInGrams : nil,
                fat: sendsNutrition ? fatInGrams : nil,
                carbs: sendsNutrition ? carbsInGrams : nil,
                grams: gramsChanged ? gramsInG : nil,
                unit: nil,
                foodId: nil,
                date: nil,
                imageUrl: imageUrl,
                categoryName: selectedCategoryName,
                categoryNameChanged: categoryNameChanged,
                nutritionMode: nutritionModeToSend,
                updatePersonalFood: updatesPersonalFood ? true : nil
            )

            return .saved
        } catch {
            handle(error)
            return .failed
        }
    }

    private func handle(_ rawError: Error) {
        switch ErrorHandler.handle(
            rawError,
            supportedFields: ["name", "grams", "calories", "protein", "fat", "carbs"]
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

    func loadImage(_ item: PhotosPickerItem?) {
        uploadedImageUrl = nil
        guard let item else {
            selectedImageData = nil
            return
        }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self) else { return }
            let optimizedImageData = await Task.detached(priority: .userInitiated) {
                ImageCompressor.optimizedJPEGData(data)
            }.value
            guard !Task.isCancelled else { return }
            selectedImageData = optimizedImageData
        }
    }

    /// Grams is the source of truth on this screen: calories and macros are derived
    /// from it in `recalculateMacros`, so converting grams alone keeps them consistent.
    func convertUnits(from old: PreferredUnits, to new: PreferredUnits) {
        guard old != new else { return }
        grams = UnitConversion.convertWeightText(grams, from: old, to: new)
    }

    private func derivedNutrition(forGrams newGrams: Double) -> NutritionValues? {
        guard newGrams > 0 else { return nil }

        if let catalogFood {
            let ratio = newGrams / 100
            return NutritionValues(
                calories: UnitConversion.roundedForNutritionStorage(
                    catalogFood.caloriesPer100g * ratio
                ),
                protein: UnitConversion.roundedForNutritionStorage(
                    (catalogFood.proteinPer100g ?? 0) * ratio
                ),
                fat: UnitConversion.roundedForNutritionStorage(
                    (catalogFood.fatPer100g ?? 0) * ratio
                ),
                carbs: UnitConversion.roundedForNutritionStorage(
                    (catalogFood.carbsPer100g ?? 0) * ratio
                )
            )
        }

        guard let baseGrams = entry.grams, baseGrams > 0 else {
            return nil
        }

        let ratio = newGrams / baseGrams
        return NutritionValues(
            calories: UnitConversion.roundedForNutritionStorage(entry.calories * ratio),
            protein: entry.protein.map {
                UnitConversion.roundedForNutritionStorage($0 * ratio)
            },
            fat: entry.fat.map {
                UnitConversion.roundedForNutritionStorage($0 * ratio)
            },
            carbs: entry.carbs.map {
                UnitConversion.roundedForNutritionStorage($0 * ratio)
            }
        )
    }

    func recalculateMacros(from gramsString: String) {
        // Manual values belong to this diary entry. Changing only its weight
        // must never silently replace them with catalog-derived nutrition.
        guard nutritionMode == .derived,
              let newGrams = toGrams(gramsString),
              let nutrition = derivedNutrition(forGrams: newGrams) else {
            return
        }

        let prefs = prefsStore.preferredUnits
        calories = UnitConversion.formatEnergyValueText(
            kcal: nutrition.calories,
            preferred: prefs
        )
        protein = nutrition.protein.map {
            UnitConversion.macroDisplay(grams: $0, preferred: prefs)
        } ?? ""
        fat = nutrition.fat.map {
            UnitConversion.macroDisplay(grams: $0, preferred: prefs)
        } ?? ""
        carbs = nutrition.carbs.map {
            UnitConversion.macroDisplay(grams: $0, preferred: prefs)
        } ?? ""
    }
}
