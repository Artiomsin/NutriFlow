import Foundation
import Observation
import SwiftUI

/// Manages the reusable portions (preset servings) attached to a product.
///
/// System portions are visible to everyone and read-only. Personal portions are
/// owned by the signed-in user and can be created, edited, and deleted. The
/// server keeps both kinds in one namespace per product, so names must be unique
/// across the two sections.
@Observable
@MainActor
final class FoodServingsViewModel {
    let food: CatalogFood

    private(set) var servings: [FoodServing]
    var isLoading = false
    var isSaving = false
    private(set) var deletingServingID: String?
    var error: AppError?
    var fieldErrors = FormFieldErrors()

    var draftName = ""
    var draftGrams = ""
    private(set) var editingServing: FoodServing?

    @ObservationIgnored private let service: FoodServiceProtocol
    @ObservationIgnored private let onServingsChanged: (([FoodServing]) -> Void)?
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    @ObservationIgnored private let prefsStore = PreferencesStore.shared
    @ObservationIgnored private var hasLoaded = false

    private static let maximumGrams = 10_000.0

    init(
        food: CatalogFood,
        service: FoodServiceProtocol,
        coordinator: AppCoordinator?,
        analyticsTracker: AnalyticsTracking? = nil,
        onServingsChanged: (([FoodServing]) -> Void)? = nil
    ) {
        self.food = food
        self.service = service
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker
        self.onServingsChanged = onServingsChanged
        self.servings = Self.sorted(food.servings ?? [])
    }


    var canManage: Bool { !food.id.isEmpty }

    var personalServings: [FoodServing] {
        servings.filter(\.isPersonal)
    }

    var systemServings: [FoodServing] {
        servings.filter { !$0.isPersonal }
    }

    var isEditing: Bool { editingServing != nil }

    var displayUnit: String {
        UnitConversion.displayUnit(for: "g", preferred: prefsStore.preferredUnits)
    }

    var amountFieldTitle: LocalizedStringResource {
        prefsStore.preferredUnits.weight == .imperial
            ? "Amount (oz)"
            : "Amount (g)"
    }

    var draftGramsValue: Double? {
        let text = draftGrams.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UnitConversion.isValidNutritionInput(
            text,
            maximumFractionDigits: UnitConversion.portionFractionDigits
        ),
              let value = UnitConversion.parseDecimal(text),
              value > 0 else {
            return nil
        }

        let grams = UnitConversion.grams(
            fromDisplay: value,
            baseUnit: "g",
            preferred: prefsStore.preferredUnits
        )
        guard grams > 0, grams <= Self.maximumGrams else { return nil }
        return grams
    }

    var draftAmountSummary: String? {
        guard let grams = draftGramsValue else { return nil }
        return UnitConversion.formatPortionAmount(
            grams: grams,
            unit: "g",
            preferred: prefsStore.preferredUnits
        )
    }

    var draftCaloriesSummary: String? {
        guard let grams = draftGramsValue else { return nil }
        let kcal = food.caloriesPer100g * grams / 100
        return UnitConversion.formatEnergy(
            kcal: kcal,
            preferred: prefsStore.preferredUnits
        )
    }

    func formattedAmount(for serving: FoodServing) -> String {
        UnitConversion.formatPortionAmount(
            grams: serving.grams,
            unit: "g",
            preferred: prefsStore.preferredUnits
        )
    }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "food_servings"))
    }

    func load() async {
        guard canManage, !hasLoaded, !isLoading else { return }

        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let refreshed = try await service.getFoodById(food.id)
            hasLoaded = true
            apply(refreshed.servings ?? [])
        } catch {
            let mapped = ErrorMapper.map(error)
            self.error = mapped == .cancelled ? nil : mapped
            if mapped == .unauthorized || mapped == .sessionExpired {
                coordinator?.goToAuth()
            }
        }
    }

    func retryLoad() {
        Task { await load() }
    }

    private func apply(_ updated: [FoodServing]) {
        servings = Self.sorted(updated)
        onServingsChanged?(servings)
    }

    func startAdding() {
        editingServing = nil
        draftName = ""
        draftGrams = ""
        fieldErrors.removeAll()
        error = nil
    }

    func startEditing(_ serving: FoodServing) {
        guard serving.isPersonal else { return }
        editingServing = serving
        draftName = serving.name
        draftGrams = displayAmount(for: serving.grams)
        fieldErrors.removeAll()
        error = nil
    }

    func cancelEditing() {
        editingServing = nil
        draftName = ""
        draftGrams = ""
        fieldErrors.removeAll()
        error = nil
    }

    func clearFieldError(_ field: String) {
        fieldErrors.clear(field)
        error = nil
    }

    private func displayAmount(for grams: Double) -> String {
        let value = UnitConversion.displayValue(
            fromGrams: grams,
            baseUnit: "g",
            preferred: prefsStore.preferredUnits
        )
        return UnitConversion.formatDisplayValue(value, displayUnit: displayUnit)
    }

    func save() async -> Bool {
        guard canManage, !isSaving else { return false }
        guard let (name, grams) = validatedDraft() else { return false }

        isSaving = true
        error = nil
        defer { isSaving = false }

        do {
            let saved: FoodServing
            if let editingServing {
                saved = try await service.updateServing(
                    foodID: food.id,
                    servingID: editingServing.id,
                    name: name,
                    grams: grams
                )
            } else {
                saved = try await service.createServing(
                    foodID: food.id,
                    name: name,
                    grams: grams
                )
            }

            upsert(saved)
            cancelEditing()
            return true
        } catch {
            handleMutationError(error)
            return false
        }
    }

    func retrySave() {
        Task { _ = await save() }
    }

    func delete(_ serving: FoodServing) async -> Bool {
        guard canManage, serving.isPersonal, deletingServingID == nil else {
            return false
        }

        deletingServingID = serving.id
        error = nil
        defer { deletingServingID = nil }

        do {
            try await service.deleteServing(foodID: food.id, servingID: serving.id)
            removeLocally(serving)
            return true
        } catch {
            // A portion deleted on another device is already gone; treat the
            // missing row as success so the local list converges with the server.
            if ErrorMapper.map(error) == .notFound {
                removeLocally(serving)
                return true
            }
            handleMutationError(error)
            return false
        }
    }

    private func upsert(_ serving: FoodServing) {
        if let index = servings.firstIndex(where: { $0.id == serving.id }) {
            servings[index] = serving
        } else {
            servings.append(serving)
        }
        servings = Self.sorted(servings)
        onServingsChanged?(servings)
    }

    private func removeLocally(_ serving: FoodServing) {
        servings.removeAll { $0.id == serving.id }
        onServingsChanged?(servings)
    }

    private var trimmedName: String {
        draftName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func validatedDraft() -> (name: String, grams: Double)? {
        fieldErrors.removeAll()
        error = nil

        var isValid = true

        if trimmedName.isEmpty {
            fieldErrors.set(
                FormErrorMapper.message(for: FieldErrorCode.required.rawValue),
                for: "name"
            )
            isValid = false
        } else if trimmedName.count > 100 {
            fieldErrors.set(
                FormErrorMapper.message(for: FieldErrorCode.tooLong.rawValue),
                for: "name"
            )
            isValid = false
        } else if servings.contains(where: {
            $0.id != editingServing?.id && $0.name == trimmedName
        }) {
            fieldErrors.set("A portion with this name already exists.", for: "name")
            isValid = false
        }

        let gramsText = draftGrams.trimmingCharacters(in: .whitespacesAndNewlines)
        var grams: Double?

        if gramsText.isEmpty {
            fieldErrors.set(
                FormErrorMapper.message(for: FieldErrorCode.required.rawValue),
                for: "grams"
            )
            isValid = false
        } else if !UnitConversion.isValidNutritionInput(
            gramsText,
            maximumFractionDigits: UnitConversion.portionFractionDigits
        ) || UnitConversion.parseDecimal(gramsText) == nil {
            fieldErrors.set(
                "Enter a valid amount with up to 3 decimal places.",
                for: "grams"
            )
            isValid = false
        } else if let value = UnitConversion.parseDecimal(gramsText) {
            let converted = UnitConversion.grams(
                fromDisplay: value,
                baseUnit: "g",
                preferred: prefsStore.preferredUnits
            )

            if converted <= 0 {
                fieldErrors.set("Enter an amount greater than 0.", for: "grams")
                isValid = false
            } else if converted > Self.maximumGrams {
                fieldErrors.set(
                    "Enter an amount up to 10 kg (10,000 g).",
                    for: "grams"
                )
                isValid = false
            } else {
                grams = UnitConversion.roundedForGramStorage(converted)
            }
        }

        guard isValid, let grams else { return nil }
        return (trimmedName, grams)
    }

    private func handleMutationError(_ rawError: Error) {
        switch ErrorHandler.handle(rawError, supportedFields: ["name", "grams"]) {
        case .fieldErrors(let errors):
            fieldErrors = errors
        case .general(let appError):
            if appError == .unauthorized || appError == .sessionExpired {
                coordinator?.goToAuth()
                return
            }

            if appError == .conflict {
                fieldErrors.set("A portion with this name already exists.", for: "name")
                return
            }

            error = appError == .cancelled ? nil : appError
        }
    }

    private static func sorted(_ servings: [FoodServing]) -> [FoodServing] {
        servings.sorted {
            if $0.grams != $1.grams {
                return $0.grams < $1.grams
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
