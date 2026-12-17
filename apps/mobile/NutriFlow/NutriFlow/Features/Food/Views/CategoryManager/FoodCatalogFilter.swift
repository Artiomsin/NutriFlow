import Foundation

enum FoodCatalogFilter: Hashable {
    case all
    case uncategorized
    case category(String)
}
