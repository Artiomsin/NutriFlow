import SwiftUI

struct ProgressRingSectionView: View {
    let title: String
    let firstGroupTitle: String
    let firstGroupItems: [ProgressRingItem]
    let secondGroupTitle: String
    let secondGroupItems: [ProgressRingItem]

    var body: some View {
        if !firstGroupItems.isEmpty || !secondGroupItems.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)

                ProgressRingGroupView(
                    title: firstGroupTitle,
                    items: firstGroupItems,
                    columnCount: 2
                )

                ProgressRingGroupView(
                    title: secondGroupTitle,
                    items: secondGroupItems,
                    columnCount: 3
                )
            }
            .padding(16)
            .background(AppColors.surface, in: .rect(cornerRadius: AppRadius.large))
        }
    }
}
