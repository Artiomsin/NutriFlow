import SwiftUI

struct ProgressRingItem: Identifiable {
    let icon: String
    let color: Color
    let title: String
    let pct: Int
    let source: String

    var id: String {
        "\(source)-\(title)-\(icon)"
    }
}
