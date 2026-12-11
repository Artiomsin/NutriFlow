import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case en
    case ru

    var id: Self { self }

    var locale: Locale {
        switch self {
        case .system:
            .current
        case .en:
            Locale(identifier: "en")
        case .ru:
            Locale(identifier: "ru")
        }
    }

    /// Picker labels follow the UI language: EN shows
    /// System/English/Russian, RU shows Системный/Английский/Русский.
    var title: LocalizedStringKey {
        switch self {
        case .system:
            "System"
        case .en:
            "English"
        case .ru:
            "Russian"
        }
    }
}
