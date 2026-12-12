import SwiftUI

struct ProgressRingItem: Identifiable {
    let icon: String
    let color: Color
    let title: LocalizedStringResource
    let pct: Int
    let source: String

    var id: String {
        "\(source)-\(icon)-\(pct)"
    }
}
