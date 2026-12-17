import Foundation

enum FoodSortOption: CaseIterable, Hashable {
    case recentlyAdded
    case oldestFirst
    case nameAscending
    case nameDescending

    var title: LocalizedStringResource {
        switch self {
        case .recentlyAdded:
            "food_manager.sort_recent"
        case .oldestFirst:
            "food_manager.sort_oldest"
        case .nameAscending:
            "food_manager.sort_name_ascending"
        case .nameDescending:
            "food_manager.sort_name_descending"
        }
    }

    var managerSort: FoodManagerSort {
        switch self {
        case .recentlyAdded: .recentlyAdded
        case .oldestFirst: .oldestFirst
        case .nameAscending: .nameAscending
        case .nameDescending: .nameDescending
        }
    }
}
