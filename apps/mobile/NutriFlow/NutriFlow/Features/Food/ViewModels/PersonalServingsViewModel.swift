import Foundation
import Observation

@Observable
@MainActor
final class PersonalServingsViewModel {
    private(set) var servings: [PersonalServingTemplate] = []
    var isLoading = false
    var error: AppError?

    @ObservationIgnored private let service: FoodServiceProtocol
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let loadsOnAppear: Bool

    init(
        service: FoodServiceProtocol,
        coordinator: AppCoordinator?,
        initialServings: [PersonalServingTemplate] = [],
        loadsOnAppear: Bool = true
    ) {
        self.service = service
        self.coordinator = coordinator
        self.servings = initialServings
        self.loadsOnAppear = loadsOnAppear
    }

    func load() async {
        guard loadsOnAppear, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            servings = try await service.getPersonalServings()
        } catch {
            handle(error)
        }
    }

    func create(name: String, grams: Double) async -> Bool {
        do {
            let serving = try await service.createPersonalServing(name: name, grams: grams, foodID: nil)
            servings.append(serving)
            sort()
            return true
        } catch { handle(error); return false }
    }

    func update(id: String, name: String?, grams: Double?) async -> Bool {
        do {
            let updated = try await service.updatePersonalServing(id: id, name: name, grams: grams)
            replace(updated)
            return true
        } catch { handle(error); return false }
    }

    func delete(_ serving: PersonalServingTemplate) async -> Bool {
        do {
            try await service.deletePersonalServing(id: serving.id)
            servings.removeAll { $0.id == serving.id }
            return true
        } catch { handle(error); return false }
    }

    func unlink(servingID: String, foodID: String) async -> Bool {
        do {
            try await service.unlinkPersonalServing(id: servingID, foodID: foodID)
            guard let index = servings.firstIndex(where: { $0.id == servingID }) else { return true }
            let current = servings[index]
            servings[index] = PersonalServingTemplate(id: current.id, name: current.name, grams: current.grams, createdAt: current.createdAt, foods: current.foods.filter { $0.id != foodID })
            return true
        } catch { handle(error); return false }
    }

    func link(servingID: String, foodID: String) async -> Bool {
        do {
            replace(try await service.linkPersonalServing(id: servingID, foodID: foodID))
            return true
        } catch { handle(error); return false }
    }

    func makeFoodSearchViewModel() -> FoodSearchViewModel {
        FoodSearchViewModel(service: service)
    }

    private func replace(_ serving: PersonalServingTemplate) {
        if let index = servings.firstIndex(where: { $0.id == serving.id }) { servings[index] = serving } else { servings.append(serving) }
        sort()
    }

    private func sort() { servings.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    private func handle(_ error: Error) {
        let mapped = ErrorMapper.map(error)
        self.error = mapped == .cancelled ? nil : mapped
        if mapped == .unauthorized || mapped == .sessionExpired { coordinator?.goToAuth() }
    }
}
