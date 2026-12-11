import SwiftUI

struct ProgressRingGroupView: View {
    let title: LocalizedStringResource
    let items: [ProgressRingItem]
    let columnCount: Int

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.textSecondary)

                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 12),
                        count: columnCount
                    ),
                    spacing: 14
                ) {
                    ForEach(items) { item in
                        RingProgressView(
                            pct: item.pct,
                            color: item.color,
                            icon: item.icon,
                            title: item.title,
                            value: "",
                            unit: "",
                            compact: true
                        )
                    }
                }
            }
        }
    }
}
