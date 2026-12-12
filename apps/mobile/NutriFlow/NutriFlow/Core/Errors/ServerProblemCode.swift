import Foundation

/// Stable server problem codes that have client-owned, localized presentations.
/// Unknown codes intentionally use the generic error fallback.
enum ServerProblemCode: String, Equatable, Sendable {
    case goalAdjustmentNotAvailable = "goal_adjustment_not_available"

    init?(serverCode: String?) {
        guard let serverCode else { return nil }
        self.init(rawValue: serverCode)
    }

    var title: LocalizedStringResource {
        switch self {
        case .goalAdjustmentNotAvailable:
            "Goal adjustment isn't available"
        }
    }

    var message: LocalizedStringResource {
        switch self {
        case .goalAdjustmentNotAvailable:
            "Your current plan can't be adjusted yet. Try again after more recent data is available."
        }
    }
}