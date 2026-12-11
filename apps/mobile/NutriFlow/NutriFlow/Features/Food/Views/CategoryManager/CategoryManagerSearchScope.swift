import SwiftUI

/// Search scope for filtering categories in Category Manager.
enum SearchScope: String, CaseIterable {
    case all, personal, system

    /// Human-readable title for UI display.
    var displayTitle: LocalizedStringResource {
        switch self {
        case .all: "All"
        case .personal: "Personal"
        case .system: "System"
        }
    }
}
