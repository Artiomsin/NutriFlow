import Foundation
import Observation
import SwiftUI



struct EditableScanWater: Identifiable, Sendable {
    let id = UUID()
    var isSelected = true
    var amountMlText: String
    let confidence: Double?

    init(_ item: WaterAnalysisItem) {
        amountMlText = String(WaterLimits.clamp(item.amountMl))
        confidence = item.confidence
    }

    var amountMl: Int? {
        Int(amountMlText).flatMap {
            (WaterLimits.minMl...WaterLimits.maxMl).contains($0) ? $0 : nil
        }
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

    /// Canonical grams the currently displayed nutrition belongs to. Nutrition
    /// is recomputed against this value only when the weight input is
    /// committed, so typing a new weight neither rewrites the macro fields per
    /// keystroke nor makes the header disagree with the card.
    var appliedGrams: Double

    /// Text that produced `appliedGrams`. Comparing against it lets a commit
    /// skip unchanged input, so merely focusing and leaving the field cannot
    /// re-round an imperial value on a no-op edit.
    var appliedGramsText: String

    /// Category suggested by the scanned product. It is not a NutriFlow category
    /// until it matches an existing category or the person explicitly creates it.
    let suggestedCategoryName: String?
    var selectedCategoryName: String?
    var categoryID: String?
    var hasManualProductEdit = false
    var hasManualNutritionEdit = false

    /// Snapshot of the manually entered nutrition at the weight it was typed
    /// for. Weight edits rescale from this snapshot instead of the rounded
    /// text, so typing "150" character by character cannot accumulate
    /// rounding error (31 g protein stays 46.5 g, not 45 g).
    var manualAnchorGrams: Double?
    var manualCaloriesBase: Double?
    var manualProteinBase: Double?
    var manualFatBase: Double?
    var manualCarbsBase: Double?

    var caloriesText: String
    var proteinText: String
    var fatText: String
    var carbsText: String
    
    init(_ item: FoodAnalysisItem, preferred: PreferredUnits) {
        self.source = item
        
        let grams = item.grams ?? 100
        self.appliedGrams = Double(grams)
        let baseUnit = item.unit ?? "g"
        let unit = UnitConversion.displayUnit(for: baseUnit, preferred: preferred)
        let value = UnitConversion.displayValue(
            fromGrams: Double(grams),
            baseUnit: baseUnit,
            preferred: preferred
        )
        
        let gramsText = UnitConversion.formatDisplayValue(value, displayUnit: unit)
        self.nameText = item.name ?? "Unknown food"
        self.gramsText = gramsText
        self.appliedGramsText = gramsText
        // Barcode water arrives as a food item with `kind: "water"`, so it is
        // pre-selected as water and its volume is taken from the package size
        // (carried in grams/quantityMl), not from the 100 g food default.
        self.trackingMode = item.kind == "water" ? .water : .food
        self.waterAmountMlText = String(
            WaterLimits.clamp(Int(Double(item.grams ?? 250).rounded()))
        )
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

    /// The origin of the values shown on a food card. Manual changes always
    /// take precedence because the card no longer exactly reflects its source.
    enum DataSourceBadge: Equatable, Sendable {
        case catalog
        case ai
        case edited
    }

    var dataSourceBadge: DataSourceBadge {
        if hasManualProductEdit || hasManualNutritionEdit {
            return .edited
        }
        if source.source == "catalog", source.foodId != nil {
            return .catalog
        }
        return .ai
    }

    var isWaterTracking: Bool {
        trackingMode == .water
    }

    var waterAmountMl: Int? {
        Int(waterAmountMlText).flatMap {
            (WaterLimits.minMl...WaterLimits.maxMl).contains($0) ? $0 : nil
        }
    }
    
    var baseUnit: String { source.unit ?? "g" }
    
    
    var baseGrams: Double { source.grams ?? 100 }
    var baseCalories: Double { source.bestCalories ?? source.calories ?? 0 }
    
    /// Weight currently typed in the field, or nil when it is not a positive
    /// number. Returned in canonical grams (or ml), so imperial input is
    /// converted exactly once, when the edit is committed.
    func parsedGrams(preferred: PreferredUnits) -> Double? {
        guard let value = UnitConversion.parseDecimal(gramsText), value > 0 else {
            return nil
        }
        // Canonical value is rounded to the portion precision the API stores.
        return UnitConversion.grams(fromDisplay: value, baseUnit: baseUnit, preferred: preferred)
    }

    /// Canonical weight used for saving: the committed value, or what is
    /// currently typed when it is valid.
    func grams(preferred: PreferredUnits) -> Double {
        parsedGrams(preferred: preferred) ?? appliedGrams
    }

    /// Nutrition always reflects `appliedGrams`, the last committed weight.
    var ratio: Double {
        baseGrams > 0 ? appliedGrams / baseGrams : 0
    }
    
    /// Matched catalogue items are always derived from their unrounded per-100 g values.
    /// This matches the backend even after the portion has been edited.
    private func catalogNutrition(
        _ per100g: Double?,
        preferred: PreferredUnits
    ) -> Double? {
        guard source.catalogCaloriesPer100g != nil, !hasManualNutritionEdit else { return nil }
        return UnitConversion.roundedForNutritionStorage(
            (per100g ?? 0) * appliedGrams / 100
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
        let ratioValue = ratio
        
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
    
    /// Applies a committed weight and recalculates nutrition against it once.
    /// Typing a weight only changes the text until this is called, so the
    /// displayed macros never flicker per keystroke.
    mutating func applyGrams(_ grams: Double, preferred: PreferredUnits) {
        guard grams > 0 else { return }
        appliedGrams = grams
        appliedGramsText = gramsText

        if hasManualNutritionEdit {
            rescaleManualNutrition(preferred: preferred)
        } else {
            recalculateMacros(preferred: preferred)
        }
    }

    private mutating func rescaleManualNutrition(preferred: PreferredUnits) {
        // Older editing states may not carry a snapshot yet: take one from the
        // values that were on screen for the applied weight.
        if manualAnchorGrams == nil {
            manualAnchorGrams = appliedGrams
            manualCaloriesBase = UnitConversion.parseDecimal(caloriesText).map {
                UnitConversion.energyToKcal($0, preferred: preferred)
            }
            manualProteinBase = UnitConversion.macroGrams(fromDisplay: proteinText, preferred: preferred)
            manualFatBase = UnitConversion.macroGrams(fromDisplay: fatText, preferred: preferred)
            manualCarbsBase = UnitConversion.macroGrams(fromDisplay: carbsText, preferred: preferred)
        }

        guard let anchor = manualAnchorGrams, anchor > 0 else {
            recalculateMacros(preferred: preferred)
            return
        }

        // Always scale from the manual snapshot at its own weight, never from
        // the rounded text, so repeated edits cannot drift.
        let scale = appliedGrams / anchor
        if let base = manualCaloriesBase {
            caloriesText = UnitConversion.formatEnergyValueText(
                kcal: base * scale,
                preferred: preferred
            )
        }
        if let base = manualProteinBase {
            proteinText = Self.macroText(base * scale, preferred: preferred)
        }
        if let base = manualFatBase {
            fatText = Self.macroText(base * scale, preferred: preferred)
        }
        if let base = manualCarbsBase {
            carbsText = Self.macroText(base * scale, preferred: preferred)
        }
    }

    /// Remembers the manually entered nutrition together with the weight it
    /// belongs to. Every later weight edit rescales from this snapshot.
    mutating func captureManualAnchor(preferred: PreferredUnits) {
        guard appliedGrams > 0 else { return }

        manualAnchorGrams = appliedGrams
        manualCaloriesBase = UnitConversion.parseDecimal(caloriesText).map {
            UnitConversion.energyToKcal($0, preferred: preferred)
        }
        manualProteinBase = UnitConversion.macroGrams(fromDisplay: proteinText, preferred: preferred)
        manualFatBase = UnitConversion.macroGrams(fromDisplay: fatText, preferred: preferred)
        manualCarbsBase = UnitConversion.macroGrams(fromDisplay: carbsText, preferred: preferred)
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
        trackInitialAnalysisAnalytics()
    }
    
    /// Measures how often scanning finds water and how often the result is
    /// clipped, so the water flow can be monitored in production.
    private func trackInitialAnalysisAnalytics() {
        let waterCount = items.reduce(into: 0) { count, item in
            switch item {
            case .water:
                count += 1
            case .food(let food):
                if food.isWaterTracking {
                    count += 1
                }
            }
        }
        if waterCount > 0 {
            analyticsTracker?.track(.waterDetected(count: waterCount, totalMl: totalWaterMl))
        }
        if showsItemLimitNotice {
            analyticsTracker?.track(.scanResultTruncated(shown: items.count))
        }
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
    
    /// Food weight and liquid volume are different units and must not be added
    /// together. Foods measured in millilitres are reported separately from
    /// grams; water has its own total in the header.
    var totalFoodGrams: Double {
        selectedFoodItems
            .filter { $0.baseUnit != "ml" }
            .map(\.appliedGrams)
            .reduce(0, +)
    }
    
    var totalFoodMl: Int {
        selectedFoodItems
            .filter { $0.baseUnit == "ml" }
            .map { Int($0.appliedGrams.rounded()) }
            .reduce(0, +)
    }
    
    var totalCaloriesText: String {
        UnitConversion.formatEnergy(
            kcal: totalCalories,
            preferred: preferredUnits
        )
    }
    
    var totalGramsText: String {
        UnitConversion.formatMacro(grams: totalFoodGrams, preferred: preferredUnits)
    }
    
    var totalFoodMlText: String? {
        totalFoodMl > 0 ? "\(totalFoodMl) ml" : nil
    }

    var totalWaterMl: Int {
        selectedWaterItems.compactMap(\.amountMl).reduce(0, +)
            + selectedBarcodeWaterItems.compactMap(\.waterAmountMl).reduce(0, +)
    }
    
    /// The analysis endpoint returns at most eight items. When exactly eight
    /// come back, the photo may have contained more, so the result screen says
    /// so instead of silently hiding them.
    var showsItemLimitNotice: Bool {
        items.count >= Self.maxAnalysisItems
    }
    
    private static let maxAnalysisItems = 8

    /// True while the weight field does not contain a value that can be saved.
    func hasInvalidWeight(_ item: EditableScanFood) -> Bool {
        guard let value = UnitConversion.parseDecimal(item.gramsText) else {
            return true
        }
        return value <= 0
    }
    
    func updateName(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        // TextField can write its current value while gaining focus. That is
        // not an edit and must not change the provenance badge.
        guard item.nameText != text else { return }

        item.nameText = text
        item.hasManualProductEdit = true
        clearFieldError(for: id, field: "name")
        items[index] = .food(item)
    }
    
    func updateCaloriesText(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        // A no-op write from focus must preserve the original source.
        guard item.caloriesText != text else { return }

        item.caloriesText = text
        item.hasManualProductEdit = true
        item.hasManualNutritionEdit = true
        item.captureManualAnchor(preferred: preferredUnits)
        clearFieldError(for: id, field: "calories")
        items[index] = .food(item)
    }
    
    func updateMacroText(id: UUID, field: EditableScanFood.MacroField, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        let currentText: String
        switch field {
        case .protein:
            currentText = item.proteinText
        case .fat:
            currentText = item.fatText
        case .carbs:
            currentText = item.carbsText
        }

        // Do not turn a focus event into a manual nutrition change.
        guard currentText != text else { return }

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
        item.captureManualAnchor(preferred: preferredUnits)
        let fieldName: String
        switch field {
        case .protein: fieldName = "protein"
        case .fat: fieldName = "fat"
        case .carbs: fieldName = "carbs"
        }
        clearFieldError(for: id, field: fieldName)
        items[index] = .food(item)
    }
    
    /// Records what the person is typing. Nutrition is deliberately not
    /// recomputed here: the field is committed once editing ends, so typing
    /// "150" cannot produce intermediate 1 → 15 → 150 values or rounding drift.
    func updateGramsText(id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        item.gramsText = text
        clearFieldError(for: id, field: "grams")
        items[index] = .food(item)
    }

    /// Applies the typed weight and recalculates nutrition against it.
    /// Called when the weight field loses focus and before saving.
    func commitGrams(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard case .food(var item) = items[index] else { return }
        // Nothing typed since the last commit: leave the stored weight alone.
        guard item.gramsText != item.appliedGramsText else { return }
        guard let grams = item.parsedGrams(preferred: preferredUnits) else { return }

        if grams == item.appliedGrams {
            // Same amount written differently (for example "100" vs "100.0"):
            // adopt the text without touching the nutrition.
            item.appliedGramsText = item.gramsText
        } else {
            item.applyGrams(grams, preferred: preferredUnits)
        }
        items[index] = .food(item)
    }

    /// Commits every weight field so a save cannot use stale amounts.
    func commitAllGrams() {
        for item in items {
            guard case .food = item else { continue }
            commitGrams(id: item.id)
        }
    }

    // MARK: - Portions

    /// The card whose portion sheet is open, plus the identifiers the sheet
    /// needs to load the right portions without re-reading the item list.
    struct PortionTarget: Identifiable, Equatable {
        let id: UUID
        let foodID: String?
        let name: String
        let unit: String
    }

    var portionTarget: PortionTarget?

    private(set) var personalTemplates: [PersonalServingTemplate] = []
    private(set) var servingsByFoodID: [String: [FoodServing]] = [:]
    private(set) var catalogFoodsByID: [String: CatalogFood] = [:]
    var isLoadingPortions = false
    var portionsError: AppError?
    @ObservationIgnored private var hasLoadedPersonalTemplates = false

    /// AI-only items offer the portion chip only when the person already has
    /// reusable portions, so a card never opens a sheet with nothing inside.
    func canOfferPortions(for item: EditableScanFood) -> Bool {
        guard !item.isWaterTracking else { return false }
        if item.source.foodId != nil { return true }
        return !personalTemplates.isEmpty
    }

    func openPortions(for itemID: UUID) {
        guard case .food(let item)? = items.first(where: { $0.id == itemID }),
              !item.isWaterTracking else {
            return
        }
        portionTarget = PortionTarget(
            id: itemID,
            foodID: item.source.foodId,
            name: item.name,
            unit: item.baseUnit
        )
        portionsError = nil
        // Avoid flashing an empty state before the lazy load starts.
        let needsProductLoad = item.source.foodId.map { servingsByFoodID[$0] == nil } ?? false
        isLoadingPortions = needsProductLoad || !hasLoadedPersonalTemplates
        Task { await loadPortions(for: itemID) }
    }

    /// Loads the reusable portions once per screen so the chip visibility is
    /// known before any sheet is opened.
    func loadPersonalPortionsIfNeeded() async {
        guard !hasLoadedPersonalTemplates else { return }
        _ = await fetchPersonalPortions()
    }

    /// Loads what the open sheet shows: personal templates once, then the
    /// catalogue portions of the matched product, cached per food id.
    func loadPortions(for itemID: UUID) async {
        guard let target = portionTarget, target.id == itemID else { return }
        isLoadingPortions = true
        portionsError = nil
        defer { isLoadingPortions = false }

        if !hasLoadedPersonalTemplates {
            let personalError = await fetchPersonalPortions()
            if let personalError, target.foodID == nil {
                portionsError = personalError
            }
        }

        guard let foodID = target.foodID, servingsByFoodID[foodID] == nil else { return }

        do {
            let food = try await service.getFoodById(foodID)
            catalogFoodsByID[foodID] = food
            servingsByFoodID[foodID] = food.servings ?? []
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped == .unauthorized || mapped == .sessionExpired {
                coordinator?.goToAuth()
            }
            portionsError = mapped == .cancelled ? nil : mapped
        }
    }

    func retryPortions() {
        guard let target = portionTarget else { return }
        if let foodID = target.foodID {
            servingsByFoodID[foodID] = nil
        }
        Task { await loadPortions(for: target.id) }
    }

    func servings(for target: PortionTarget) -> [FoodServing] {
        guard let foodID = target.foodID else { return [] }
        return servingsByFoodID[foodID] ?? []
    }

    func canConfigurePortions(for target: PortionTarget) -> Bool {
        guard let foodID = target.foodID else { return false }
        return catalogFoodsByID[foodID] != nil
    }

    func makeFoodServingsViewModel(foodID: String) -> FoodServingsViewModel? {
        guard let food = catalogFoodsByID[foodID] else { return nil }
        return FoodServingsViewModel(
            food: food,
            service: service,
            coordinator: coordinator,
            onServingsChanged: { [weak self] servings in
                self?.servingsByFoodID[foodID] = servings
            }
        )
    }

    func makePersonalServingsViewModel() -> PersonalServingsViewModel {
        PersonalServingsViewModel(
            service: service,
            coordinator: coordinator,
            initialServings: personalTemplates
        )
    }

    func reloadPersonalPortions() async {
        hasLoadedPersonalTemplates = false
        _ = await fetchPersonalPortions()
    }

    func apply(serving: FoodServing) {
        guard let target = portionTarget else { return }
        applyGrams(serving.grams, to: target.id)
    }

    func apply(template: PersonalServingTemplate) {
        guard let target = portionTarget else { return }
        applyGrams(template.grams, to: target.id)
    }

    /// A portion is just a shortcut for the weight field: it fills the text and
    /// commits it through the same path as a typed amount, so nutrition,
    /// imperial units, and manual edits keep working unchanged.
    private func applyGrams(_ grams: Double, to itemID: UUID) {
        guard grams > 0,
              let index = items.firstIndex(where: { $0.id == itemID }),
              case .food(let item) = items[index] else {
            return
        }

        let displayValue = UnitConversion.displayValue(
            fromGrams: grams,
            baseUnit: item.baseUnit,
            preferred: preferredUnits
        )
        let displayUnit = UnitConversion.displayUnit(
            for: item.baseUnit,
            preferred: preferredUnits
        )
        let text = UnitConversion.formatDisplayValue(displayValue, displayUnit: displayUnit)

        updateGramsText(id: itemID, text)
        commitGrams(id: itemID)
        portionTarget = nil
    }

    @discardableResult
    private func fetchPersonalPortions() async -> AppError? {
        do {
            personalTemplates = try await service.getPersonalServings()
            hasLoadedPersonalTemplates = true
            return nil
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped == .unauthorized || mapped == .sessionExpired {
                coordinator?.goToAuth()
            }
            return mapped == .cancelled ? nil : mapped
        }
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
        let previous = item.trackingMode
        guard previous != mode else { return }
        item.trackingMode = mode
        if mode == .water, item.waterAmountMl == nil {
            // Seed a valid volume from the committed weight when switching a
            // food item to water, so the row does not open with an invalid 0.
            let seed = Int(item.appliedGrams.rounded())
            item.waterAmountMlText = String(WaterLimits.clamp(seed > 0 ? seed : 250))
        }
        clearFieldError(for: id, field: "waterAmountMl")
        items[index] = .food(item)
        analyticsTracker?.track(
            .trackingTypeOverridden(
                from: previous == .water ? "water" : "food",
                to: mode == .water ? "water" : "food"
            )
        )
    }

    /// Turns a photo-detected water item into an editable food row so its type
    /// can be corrected (for example when tea was classified as water). The row
    /// starts as a regular food so pressing "Not water?" already switches the
    /// entry type; its volume is kept as the weight for rescaling.
    func convertWaterToFood(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              case .water(let water) = items[index] else { return }

        let amountMl = water.amountMl ?? 250
        let item = FoodAnalysisItem(
            name: "Water",
            category: nil,
            grams: Double(amountMl),
            calories: 0,
            protein: 0,
            fat: 0,
            carbs: 0,
            unit: "ml",
            imageUrl: nil,
            confidence: water.confidence,
            foodId: nil,
            barcode: nil,
            source: "ai",
            aiCalories: 0,
            catalogCalories: nil,
            catalogCaloriesPer100g: nil,
            catalogProteinPer100g: nil,
            catalogFatPer100g: nil,
            catalogCarbsPer100g: nil,
            kind: "food"
        )

        var editable = EditableScanFood(item, preferred: preferredUnits)
        editable.isSelected = water.isSelected
        editable.trackingMode = .food
        items[index] = .food(editable)
        analyticsTracker?.track(.trackingTypeOverridden(from: "water", to: "food"))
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
        if calories == nil || calories! < 0 {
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
        // Apply any weight that is still focused so totals and the request use
        // the same committed value the fields show.
        commitAllGrams()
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
        
        let succeeded = selected.count - failed.count
        analyticsTracker?.track(.partialSave(succeeded: succeeded, total: selected.count))
        error = .partialSave(
            succeeded: succeeded,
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
