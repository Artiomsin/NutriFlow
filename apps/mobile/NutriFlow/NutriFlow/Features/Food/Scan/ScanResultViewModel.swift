import Foundation
import Observation
import SwiftUI



struct EditableScanWater: Identifiable, Sendable {
    let id = UUID()
    var isSelected = true
    var amountMlText: String
    let confidence: Double?

    init(_ item: WaterAnalysisItem) {
        amountMlText = String(item.amountMl)
        confidence = item.confidence
    }

    var amountMl: Int? {
        Int(amountMlText).flatMap { (50...2_000).contains($0) ? $0 : nil }
    }
}

struct EditableScanFood: Identifiable, Sendable {
    enum MacroField: Sendable {
        case protein
        case fat
        case carbs
    }

    enum TrackingMode: Hashable, Sendable {
        case food
        case water
    }
    
    let id = UUID()
    let source: FoodAnalysisItem
    
    var isSelected = true
    var nameText: String
    var gramsText: String
    var waterAmountMlText: String
    var trackingMode: TrackingMode = .food

    /// Category suggested by the scanned product. It is not a NutriFlow category
    /// until it matches an existing category or the person explicitly creates it.
    let suggestedCategoryName: String?
    var selectedCategoryName: String?
    var categoryID: String?
    var hasManualProductEdit = false
    var hasManualNutritionEdit = false
    var caloriesText: String
    var proteinText: String
    var fatText: String
    var carbsText: String
    
    init(_ item: FoodAnalysisItem, preferred: PreferredUnits) {
        self.source = item
        
        let grams = item.grams ?? 100
        let baseUnit = item.unit ?? "g"
        let unit = UnitConversion.displayUnit(for: baseUnit, preferred: preferred)
        let value = UnitConversion.displayValue(
            fromGrams: Double(grams),
            baseUnit: baseUnit,
            preferred: preferred
        )
        
        self.nameText = item.name ?? "Unknown food"
        self.gramsText = UnitConversion.formatDisplayValue(value, displayUnit: unit)
        self.waterAmountMlText = String(Int(grams.rounded()))
        let suggestedCategory = item.category?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.suggestedCategoryName = suggestedCategory?.isEmpty == false ? suggestedCategory : nil
        self.selectedCategoryName = nil
        self.categoryID = nil
        
        let baseCalories = item.bestCalories ?? item.calories ?? 0
        self.caloriesText = UnitConversion.formatEnergyValueText(kcal: baseCalories, preferred: preferred)
        self.proteinText = Self.macroText(item.protein, preferred: preferred)
        self.fatText = Self.macroText(item.fat, preferred: preferred)
        self.carbsText = Self.macroText(item.carbs, preferred: preferred)
    }
    
    var name: String {
        let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (source.name ?? "Unknown food") : trimmed
    }
    
    /// Only a category selected in NutriFlow is sent to the backend.
    var categoryName: String? { selectedCategoryName }
    
    var imageURL: URL? {
        source.imageUrl.flatMap(ImageURLResolver.resolve)
    }

    var isBarcodeProduct: Bool {
        source.barcode != nil
    }

    var isWaterTracking: Bool {
        trackingMode == .water
    }

    var waterAmountMl: Int? {
        Int(waterAmountMlText).flatMap { (50...2_000).contains($0) ? $0 : nil }
    }
    
    var baseUnit: String { source.unit ?? "g" }
    
    
    var baseGrams: Double { source.grams ?? 100 }
    var baseCalories: Double { source.bestCalories ?? source.calories ?? 0 }
    
    func gramsDouble(preferred: PreferredUnits) -> Double {
        UnitConversion.grams(
            fromText: gramsText,
            baseUnit: baseUnit,
            fallback: baseGrams,
            preferred: preferred
        )
    }
    
    func grams(preferred: PreferredUnits) -> Double {
        gramsDouble(preferred: preferred)
    }
    
    func ratio(preferred: PreferredUnits) -> Double {
        gramsDouble(preferred: preferred) / baseGrams
    }
    
    /// Matched catalogue items are always derived from their unrounded per-100 g values.
    /// This matches the backend even after the portion has been edited.
    private func catalogNutrition(
        _ per100g: Double?,
        preferred: PreferredUnits
    ) -> Double? {
        guard source.catalogCaloriesPer100g != nil, !hasManualNutritionEdit else { return nil }
        return UnitConversion.roundedForNutritionStorage(
            (per100g ?? 0) * gramsDouble(preferred: preferred) / 100
        )
    }

    func calories(preferred: PreferredUnits) -> Double {
        if let calories = catalogNutrition(
            source.catalogCaloriesPer100g,
            preferred: preferred
        ) {
            return calories
        }

        guard let value = UnitConversion.parseDecimal(caloriesText) else { return baseCalories }
        return UnitConversion.energyToKcal(value, preferred: preferred)
    }
    
    func protein(preferred: PreferredUnits) -> Double? {
        catalogNutrition(source.catalogProteinPer100g, preferred: preferred)
            ?? UnitConversion.macroGrams(fromDisplay: proteinText, preferred: preferred)
    }
    
    func fat(preferred: PreferredUnits) -> Double? {
        catalogNutrition(source.catalogFatPer100g, preferred: preferred)
            ?? UnitConversion.macroGrams(fromDisplay: fatText, preferred: preferred)
    }
    
    func carbs(preferred: PreferredUnits) -> Double? {
        catalogNutrition(source.catalogCarbsPer100g, preferred: preferred)
            ?? UnitConversion.macroGrams(fromDisplay: carbsText, preferred: preferred)
    }
    
    
    mutating func recalculateMacros(preferred: PreferredUnits) {
        if let calories = catalogNutrition(
            source.catalogCaloriesPer100g,
            preferred: preferred
        ) {
            caloriesText = UnitConversion.formatEnergyValueText(
                kcal: calories,
                preferred: preferred
            )
            proteinText = Self.macroText(
                catalogNutrition(source.catalogProteinPer100g, preferred: preferred),
                preferred: preferred
            )
            fatText = Self.macroText(
                catalogNutrition(source.catalogFatPer100g, preferred: preferred),
                preferred: preferred
            )
            carbsText = Self.macroText(
                catalogNutrition(source.catalogCarbsPer100g, preferred: preferred),
                preferred: preferred
            )
            return
        }

        guard baseGrams > 0 else { return }
        let ratioValue = ratio(preferred: preferred)
        
        caloriesText = UnitConversion.formatEnergyValueText(kcal: baseCalories * ratioValue, preferred: preferred)
        if let base = source.protein {
            proteinText = Self.macroText(
                UnitConversion.roundedForNutritionStorage(base * ratioValue),
                preferred: preferred
            )
        }
        if let base = source.fat {
            fatText = Self.macroText(
                UnitConversion.roundedForNutritionStorage(base * ratioValue),
                preferred: preferred
            )
        }
        if let base = source.carbs {
            carbsText = Self.macroText(
                UnitConversion.roundedForNutritionStorage(base * ratioValue),
                preferred: preferred
            )
        }
    }
    
    mutating func scaleManualNutrition(
        from previousGrams: Double,
        to newGrams: Double,
        preferred: PreferredUnits
    ) {
        guard hasManualNutritionEdit, previousGrams > 0, newGrams > 0 else {
            recalculateMacros(preferred: preferred)
            return
        }

        let scale = newGrams / previousGrams
        caloriesText = UnitConversion.formatEnergyValueText(
            kcal: calories(preferred: preferred) * scale,
            preferred: preferred
        )
        proteinText = Self.macroText(protein(preferred: preferred).map { $0 * scale }, preferred: preferred)
        fatText = Self.macroText(fat(preferred: preferred).map { $0 * scale }, preferred: preferred)
        carbsText = Self.macroText(carbs(preferred: preferred).map { $0 * scale }, preferred: preferred)
    }

    private static func macroText(_ grams: Double?, preferred: PreferredUnits) -> String {
        guard let grams else { return "" }
        return UnitConversion.macroDisplay(grams: grams, preferred: preferred)
    }
}

enum EditableScanResultItem: Identifiable, Sendable {
    case food(EditableScanFood)
    case water(EditableScanWater)

    var id: UUID {
        switch self {
        case .food(let item): item.id
        case .water(let item): item.id
        }
    }

    var isSelected: Bool {
        get {
            switch self {
            case .food(let item): item.isSelected
            case .water(let item): item.isSelected
            }
        }
        set {
            switch self {
            case .food(var item):
                item.isSelected = newValue
                self = .food(item)
            case .water(var item):
                item.isSelected = newValue
                self = .water(item)
            }
        }
    }
}

@Observable
@MainActor
final class ScanResultViewModel {
    
    var items: [EditableScanResultItem]
    
    var isLoading = false
    var error: AppError?
    var fieldErrors: [UUID: FormFieldErrors] = [:]
    var categories: [FoodCategory] = []
    var categoriesError: AppError?
    var creatingSuggestedCategoryID: UUID?
    @ObservationIgnored private var uploadedImageUrl: String?
    
    private let prefsStore: PreferencesStore
    private let service: FoodServiceProtocol
    private let todayFoodVM: TodayFoodViewModel
    private let waterViewModel: WaterViewModel
    private let imageData: Data?
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    
    var preferredUnits: PreferredUnits { prefsStore.preferredUnits }

    func fieldError(for itemID: UUID, field: String) -> LocalizedStringResource? {
        fieldErrors[itemID]?[field]
    }

    private func clearFieldError(for itemID: UUID, field: String) {
        guard var errors = fieldErrors[itemID] else { return }
        errors.clear(field)
        fieldErrors[itemID] = errors.isEmpty ? nil : errors
    }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "scan_result"))
    }
    
    var previewImage: UIImage? {
        guard let imageData else { return nil }
        return UIImage(data: imageData)
    }
    
    init(
        items: [ScanAnalysisItem],
        imageData: Data?,
        service: FoodServiceProtocol,
        todayFoodVM: TodayFoodViewModel,
        waterViewModel: WaterViewModel,
        coordinator: AppCoordinator?,
        prefsStore: PreferencesStore = PreferencesStore.shared,
        analyticsTracker: AnalyticsTracking? = nil
    ) {
        self.items = items.map { item in
            switch item {
            case .food(let food):
                .food(EditableScanFood(food, preferred: prefsStore.preferredUnits))
            case .water(let water):
                .water(EditableScanWater(water))
            }
        }
        self.imageData = imageData
        self.service = service
        self.todayFoodVM = todayFoodVM
        self.waterViewModel = waterViewModel
        self.coordinator = coordinator
        self.prefsStore = prefsStore
        self.analyticsTracker = analyticsTracker
    }
    
    var selectedItems: [EditableScanResultItem] {
        items.filter(\.isSelected)
    }

    var selectedFoodItems: [EditableScanFood] {
        selectedItems.compactMap {
            guard case .food(let item) = $0, !item.isWaterTracking else { return nil }
            return item
        }
    }

    var selectedBarcodeWaterItems: [EditableScanFood] {
        selectedItems.compactMap {
            guard case .food(let item) = $0, item.isWaterTracking else { return nil }
            return item
        }
    }

    var selectedWaterItems: [EditableScanWater] {
        selectedItems.compactMap {
            guard case .water(let item) = $0 else { return nil }
            return item
        }
    }
    
    var totalCalories: Double {
        selectedFoodItems.map { $0.calories(preferred: preferredUnits) }.reduce(0, +)
    }
    
    var totalGrams: Double {
        selectedFoodItems.map { $0.grams(preferred: preferredUnits) }.reduce(0, +)
    }
    
    var totalCaloriesText: String {
        UnitConversion.formatEnergy(
            kcal: totalCalories,
            preferred: preferredUnits
        )
    }
    
    var totalGramsText: String {
        UnitConversion.formatMacro(grams: totalGrams, preferred: preferredUnits)
    }

    var totalWaterMl: Int {
        selectedWaterItems.compactMap(\.amountMl).reduce(0, +)
            + selectedBarcodeWaterItems.compactMap(\.waterAmountMl).reduce(0, +)
    }
    
    func updateName(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        item.nameText = text
        item.hasManualProductEdit = true
        clearFieldError(for: id, field: "name")
        items[index] = .food(item)
    }
    
    func updateCaloriesText(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        item.caloriesText = text
        item.hasManualProductEdit = true
        item.hasManualNutritionEdit = true
        clearFieldError(for: id, field: "calories")
        items[index] = .food(item)
    }
    
    func updateMacroText(id: UUID, field: EditableScanFood.MacroField, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        switch field {
        case .protein:
            item.proteinText = text
        case .fat:
            item.fatText = text
        case .carbs:
            item.carbsText = text
        }
        item.hasManualProductEdit = true
        item.hasManualNutritionEdit = true
        let fieldName: String
        switch field {
        case .protein: fieldName = "protein"
        case .fat: fieldName = "fat"
        case .carbs: fieldName = "carbs"
        }
        clearFieldError(for: id, field: fieldName)
        items[index] = .food(item)
    }
    
    func updateGramsText(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        let previousGrams = item.gramsDouble(preferred: preferredUnits)
        item.gramsText = text
        clearFieldError(for: id, field: "grams")
        item.scaleManualNutrition(
            from: previousGrams,
            to: item.gramsDouble(preferred: preferredUnits),
            preferred: preferredUnits
        )
        items[index] = .food(item)
    }
    
    func toggle(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isSelected.toggle()
    }
    
    func setCategory(id: UUID, _ category: FoodCategory?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        item.selectedCategoryName = category?.name
        item.categoryID = category?.id
        items[index] = .food(item)
    }

    func createSuggestedCategory(for itemID: UUID) async {
        guard creatingSuggestedCategoryID == nil,
              let index = items.firstIndex(where: { $0.id == itemID }),
              case .food(let item) = items[index],
              let suggestedName = item.suggestedCategoryName else {
            return
        }

        let normalizedName = suggestedName
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !normalizedName.isEmpty else { return }

        if let existingCategory = categories.first(where: {
            $0.name.caseInsensitiveCompare(normalizedName) == .orderedSame
        }) {
            setCategory(id: itemID, existingCategory)
            return
        }

        creatingSuggestedCategoryID = itemID
        categoriesError = nil
        defer { creatingSuggestedCategoryID = nil }

        do {
            let category = try await service.createCategory(
                name: normalizedName,
                icon: nil,
                color: nil
            )
            categories.append(category)
            categories.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            setCategory(id: itemID, category)
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped == .unauthorized {
                coordinator?.goToAuth()
            }
            categoriesError = mapped == .cancelled ? nil : mapped
        }
    }

    private func applySuggestedCategories() {
        for index in items.indices {
            guard case .food(var item) = items[index],
                  item.categoryID == nil,
                  let suggestedCategoryName = item.suggestedCategoryName,
                  let category = categories.first(where: {
                      $0.name.compare(suggestedCategoryName, options: .caseInsensitive) == .orderedSame
                  }) else {
                continue
            }

            item.selectedCategoryName = category.name
            item.categoryID = category.id
            items[index] = .food(item)
        }
    }

    func updateWaterAmount(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .water(var item) = items[index] else { return }
        item.amountMlText = text
        clearFieldError(for: id, field: "amountMl")
        items[index] = .water(item)
    }

    func updateBarcodeWaterAmount(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .food(var item) = items[index] else { return }
        item.waterAmountMlText = text
        clearFieldError(for: id, field: "waterAmountMl")
        items[index] = .food(item)
    }

    func setTrackingMode(id: UUID, _ mode: EditableScanFood.TrackingMode) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .food(var item) = items[index] else { return }
        item.trackingMode = mode
        clearFieldError(for: id, field: "waterAmountMl")
        items[index] = .food(item)
    }
    
    func loadCategories() async {
        guard categories.isEmpty else { return }
        categoriesError = nil
        do {
            categories = try await service.getCategories()
            applySuggestedCategories()
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped == .unauthorized {
                coordinator?.goToAuth()
            }
            categoriesError = mapped == .cancelled ? nil : mapped
        }
    }
    
    func retryCategories() {
        Task { await loadCategories() }
    }
    
    private func validate(_ food: EditableScanFood) -> FormFieldErrors {
        var errors = FormFieldErrors()

        if food.nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.set(FormErrorMapper.message(for: FieldErrorCode.required.rawValue), for: "name")
        }
        let grams = UnitConversion.parseDecimal(food.gramsText)
        if grams == nil || grams! <= 0 {
            errors.set(FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue), for: "grams")
        }
        let calories = UnitConversion.parseDecimal(food.caloriesText)
        if calories == nil || calories! <= 0 {
            errors.set(FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue), for: "calories")
        }
        for (field, value) in [("protein", food.proteinText), ("fat", food.fatText), ("carbs", food.carbsText)] {
            if !value.isEmpty && UnitConversion.macroGrams(fromDisplay: value, preferred: preferredUnits) == nil {
                errors.set(FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue), for: field)
            }
        }
        return errors
    }

    func addToDiary() async -> Bool {
        guard !isLoading else { return false }
        let selected = selectedItems
        guard !selected.isEmpty else { return false }
        let foods = selectedFoodItems
        let water = selectedWaterItems

        if !foods.isEmpty {
            await loadCategories()
        }

        fieldErrors.removeAll()
        for food in foods {
            let errors = validate(food)
            if !errors.isEmpty {
                fieldErrors[food.id] = errors
            }
        }
        for waterItem in water where waterItem.amountMl == nil {
            var errors = FormFieldErrors()
            errors.set(FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue), for: "amountMl")
            fieldErrors[waterItem.id] = errors
        }
        for waterItem in selectedBarcodeWaterItems where waterItem.waterAmountMl == nil {
            var errors = FormFieldErrors()
            errors.set(FormErrorMapper.message(for: FieldErrorCode.invalidValue.rawValue), for: "waterAmountMl")
            fieldErrors[waterItem.id] = errors
        }
        guard fieldErrors.isEmpty else { return false }

        isLoading = true
        error = nil
        defer { isLoading = false }
        
        var imageUrl = uploadedImageUrl
        if !foods.isEmpty, imageUrl == nil, let imageData {
            do {
                imageUrl = try await service.uploadImage(imageData)
                uploadedImageUrl = imageUrl
            } catch {
                // A missing photo must not block saving the food itself.
                print("[ScanVM] photo upload failed, continuing without image")
            }
        }
        
        var failed: [String] = []
        var failedIds: [UUID] = []
        for item in foods {
            // A barcode lookup brings a remote photo instead of locally picked
            // bytes. Nothing to upload there: keep the URL the product already
            // has. The server rejects image URLs longer than 500 characters.
            let productImageUrl = item.source.imageUrl.flatMap { $0.count <= 500 ? $0 : nil }
            do {
                try await service.createFoodEntry(
                    name: item.name,
                    calories: item.calories(preferred: preferredUnits),
                    protein: item.protein(preferred: preferredUnits),
                    fat: item.fat(preferred: preferredUnits),
                    carbs: item.carbs(preferred: preferredUnits),
                    foodId: item.source.foodId,
                    grams: item.grams(preferred: preferredUnits),
                    unit: item.baseUnit,
                    categoryName: item.categoryName,
                    categoryId: item.categoryID,
                    createPersonalFood: true,
                    updatePersonalFood: item.hasManualProductEdit,
                    imageUrl: imageUrl ?? productImageUrl,
                    barcode: item.source.barcode,
                    date: nil
                )
            } catch {
                switch ErrorHandler.handle(
                    error,
                    supportedFields: ["name", "grams", "calories", "protein", "fat", "carbs"]
                ) {
                case .fieldErrors(let errors):
                    fieldErrors[item.id] = errors
                    failedIds.append(item.id)
                case .general(let appError):
                    if appError == .unauthorized {
                        coordinator?.goToAuth()
                        self.error = appError
                        return false
                    }
                    if appError != .cancelled {
                        failed.append(item.name)
                        failedIds.append(item.id)
                    }
                }
            }
        }

        for item in selectedBarcodeWaterItems {
            guard let amountMl = item.waterAmountMl else {
                failed.append(item.name)
                failedIds.append(item.id)
                continue
            }

            if !(await waterViewModel.createWater(amountMl: amountMl)) {
                failed.append("\(item.name) (\(amountMl) ml)")
                failedIds.append(item.id)
            }
        }

        for item in water {
            guard let amountMl = item.amountMl else {
                failed.append("Water")
                failedIds.append(item.id)
                continue
            }

            if !(await waterViewModel.createWater(amountMl: amountMl)) {
                failed.append("Water (\(amountMl) ml)")
                failedIds.append(item.id)
            }
        }

        if !foods.isEmpty {
            await todayFoodVM.reloadAfterMutation()
            todayFoodVM.notifyDataMutated()
        }
        
        if !fieldErrors.isEmpty && failed.isEmpty {
            for index in items.indices where !failedIds.contains(items[index].id) {
                items[index].isSelected = false
            }
            return false
        }

        if failed.isEmpty {
            return true
        }
        
        error = .partialSave(
            succeeded: selected.count - failed.count,
            total: selected.count,
            failedNames: failed
        )
        // Keep only the items that failed selected, so a retry re-sends those
        // alone instead of duplicating the ones already in the diary.
        for index in items.indices where !failedIds.contains(items[index].id) {
            items[index].isSelected = false
        }
        return false
    }
}
