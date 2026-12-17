import Foundation
import Observation

enum CategoryFoodsState: Equatable {
    case idle
    case loading
    case loaded
    case error(AppError)
}

private struct ManagerFoodRequest: Equatable {
    let categoryID: String?
    let uncategorized: Bool
    let sort: FoodManagerSort
}

@Observable
@MainActor
final class CategoryFoodsViewModel {
    var state: CategoryFoodsState = .idle
    var foods: [CatalogFood] = []
    var isUpdating = false
    var isLoadingMore = false
    var isRefreshing = false
    var hasMoreFoods = true
    var managerFacets: FoodManagerCatalogFacets?

    @ObservationIgnored private let categoryID: String?
    @ObservationIgnored private let service: FoodServiceProtocol
    @ObservationIgnored private weak var coordinator: AppCoordinator?
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    @ObservationIgnored private let managerPageSize = 30
    @ObservationIgnored private var managerCursor: String?
    @ObservationIgnored private var managerRefreshGeneration = 0
    @ObservationIgnored private var managerRequest = ManagerFoodRequest(
        categoryID: nil,
        uncategorized: false,
        sort: .recentlyAdded
    )

    init(category: FoodCategory, service: FoodServiceProtocol, coordinator: AppCoordinator? = nil, analyticsTracker: AnalyticsTracking? = nil) {
        self.categoryID = category.id
        self.service = service
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker
    }

    init(categoryID: String?, service: FoodServiceProtocol, coordinator: AppCoordinator? = nil, analyticsTracker: AnalyticsTracking? = nil) {
        self.categoryID = categoryID
        self.service = service
        self.coordinator = coordinator
        self.analyticsTracker = analyticsTracker
    }

    func makeEditPersonalFoodViewModel(for food: CatalogFood) -> EditPersonalFoodViewModel {
        EditPersonalFoodViewModel(
            food: food,
            foodService: service,
            coordinator: coordinator,
            analyticsTracker: analyticsTracker
        )
    }

    func load() async {
        if let categoryID {
            await loadManager(
                categoryID: categoryID,
                uncategorized: false,
                sort: .nameAscending
            )
            return
        }

        await loadManager(
            categoryID: managerRequest.categoryID,
            uncategorized: managerRequest.uncategorized,
            sort: managerRequest.sort
        )
    }

    func loadManager(
        categoryID: String?,
        uncategorized: Bool,
        sort: FoodManagerSort
    ) async {
        // An empty category still has valid catalog facets. Keep them while
        // switching filters so the summary card never falls back to zero.
        let preservesCurrentResults = state == .loaded && managerFacets != nil
        let previousCursor = managerCursor
        let previousHasMoreFoods = hasMoreFoods

        managerRequest = ManagerFoodRequest(
            categoryID: categoryID,
            uncategorized: uncategorized,
            sort: sort
        )
        managerRefreshGeneration &+= 1
        let refreshGeneration = managerRefreshGeneration
        managerCursor = nil
        hasMoreFoods = true
        isLoadingMore = false

        if preservesCurrentResults {
            isRefreshing = true
        } else {
            state = .loading
            foods = []
            managerFacets = nil
        }

        do {
            let response = try await service.getManagerFoods(
                categoryID: managerRequest.categoryID,
                uncategorized: managerRequest.uncategorized,
                sort: managerRequest.sort,
                cursor: nil,
                limit: managerPageSize
            )

            guard refreshGeneration == managerRefreshGeneration else { return }

            // Replace the collection only after the complete first page arrives.
            // This keeps the old list visible while the selected filter updates.
            foods = response.foods
            if managerFacets != response.facets {
                managerFacets = response.facets
            }
            managerCursor = response.page.nextCursor
            hasMoreFoods = response.page.hasMore
            isRefreshing = false
            state = .loaded

        } catch {
            guard refreshGeneration == managerRefreshGeneration else { return }

            isRefreshing = false
            if preservesCurrentResults {
                managerCursor = previousCursor
                hasMoreFoods = previousHasMoreFoods
                return
            }

            hasMoreFoods = false
            let mapped = ErrorMapper.map(error)
            state = mapped == .cancelled ? .loaded : .error(mapped)
        }
    }

    func loadMoreIfNeeded(current food: CatalogFood) async {
        guard food.id == foods.last?.id else { return }
        await loadMore()
    }

    func loadMore() async {
        guard hasMoreFoods, !isLoadingMore, !isRefreshing else { return }
        await loadNextManagerPage()
    }

    private func loadNextManagerPage() async {
        guard hasMoreFoods, !isLoadingMore, !isRefreshing else { return }

        isLoadingMore = true
        let request = managerRequest
        let cursor = managerCursor
        let refreshGeneration = managerRefreshGeneration

        do {
            let response = try await service.getManagerFoods(
                categoryID: request.categoryID,
                uncategorized: request.uncategorized,
                sort: request.sort,
                cursor: cursor,
                limit: managerPageSize
            )

            guard refreshGeneration == managerRefreshGeneration else { return }

            foods.append(contentsOf: response.foods)
            if managerFacets != response.facets {
                managerFacets = response.facets
            }
            managerCursor = response.page.nextCursor
            hasMoreFoods = response.page.hasMore
            isLoadingMore = false
            state = .loaded

        } catch {
            guard refreshGeneration == managerRefreshGeneration else { return }

            isLoadingMore = false
            hasMoreFoods = false
            let mapped = ErrorMapper.map(error)
            state = mapped == .cancelled ? .loaded : .error(mapped)
        }
    }

    func assignSelectedFoods(
        _ foodIds: Set<String>,
        to categoryId: String?
    ) async -> Bool {
        guard !foodIds.isEmpty, !isUpdating else { return false }

        isUpdating = true
        defer { isUpdating = false }

        do {
            let response = try await service.bulkUpdateFoodCategory(
                foodIds: Array(foodIds),
                categoryId: categoryId
            )

            if categoryID == nil {
                await load()
            } else {
                let updatedIDs = Set(response.foodIds)
                foods.removeAll { updatedIDs.contains($0.id) }
            }

            return true

        } catch {
            let mapped = ErrorMapper.map(error)
            state = mapped == .cancelled ? .loaded : .error(mapped)
            return false
        }
    }
}
