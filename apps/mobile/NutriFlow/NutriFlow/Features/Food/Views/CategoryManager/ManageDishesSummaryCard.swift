import SwiftUI

struct ManageDishesSummaryCard: View {
    let totalCount: Int
    let personalCount: Int
    let systemCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("food_manager.title", systemImage: "fork.knife.circle.fill")
                .font(.title3.bold())
                .foregroundStyle(AppColors.textPrimary)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AppColors.accent)

            Text("food_manager.subtitle")
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    stat(title: "food_manager.dishes", count: totalCount)
                    stat(title: "food_manager.personal", count: personalCount)
                    stat(title: "food_manager.system", count: systemCount)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        stat(title: "food_manager.dishes", count: totalCount)
                        stat(title: "food_manager.personal", count: personalCount)
                    }

                    stat(title: "food_manager.system", count: systemCount)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surface, in: .rect(cornerRadius: AppRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.accent.opacity(0.25), lineWidth: 1)
        }
        .shadow(color: AppColors.accent.opacity(0.08), radius: 8, x: 0, y: 3)
        .accessibilityElement(children: .combine)
    }

    private func stat(title: LocalizedStringResource, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(count, format: .number)
                .font(.title3.bold())
                .foregroundStyle(AppColors.accent)

            Text(title)
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(8)
        .background(AppColors.accent.opacity(0.08), in: .rect(cornerRadius: AppRadius.medium))
    }
}
