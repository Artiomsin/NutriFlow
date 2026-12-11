import SwiftUI

struct DailySummarySection: View {
    @Environment(\.locale) private var locale

    let state: DailySummaryState
    let goals: UserGoals?
    var onRetry: (() -> Void)? = nil

    var body: some View {

        VStack(alignment: .leading, spacing: 20) {

            header

            content
        }
        .id(locale.identifier)
    }

    private var header: some View {
        HStack {
            Text("Today's Overview")
                .font(.title3.weight(.bold))
                .foregroundColor(AppColors.textPrimary)
            Spacer()
        }
    }

    @ViewBuilder
    private var content: some View {

        switch state {

        case .idle, .loading:
            DailySummarySkeletonView()

        case .loaded(let summary):
            DailySummaryCard(summary: summary, goals: goals)

        case .empty:
            if let goals = goals {
                DailySummaryCard(
                    summary: DailySummary(
                        id: "", userId: "",
                        date: "",
                        totalCalories: 0,
                        totalProtein: 0,
                        totalFat: 0,
                        totalCarbs: 0,
                        totalWaterMl: 0,
                        createdAt: nil, updatedAt: nil
                    ),
                    goals: goals
                )
            } else {
                emptyState
            }

        case .error(let error):
            ErrorView(error: error, onRetry: onRetry)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(AppTypography.displayNumber)
                .foregroundColor(AppColors.textSecondary)
            Text("No data for this period")
                .font(.headline)
                .foregroundColor(AppColors.textSecondary)
            Text("Start tracking to see statistics")
                .font(.subheadline)
                .foregroundColor(AppColors.textTertiary )
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Daily Summary — Loading") {
    DailySummarySection(
        state: .loading,
        goals: nil
    )
    .padding()
    .background(AppColors.background)
}

#Preview("Daily Summary — Loaded") {
    DailySummarySection(
        state: .loaded(
            DailySummary(
                id: "1",
                userId: "1",
                date: "2026-05-18",
                totalCalories: 1250,
                totalProtein: 85,
                totalFat: 42,
                totalCarbs: 120,
                totalWaterMl: 1750,
                createdAt: "2026-05-18T10:00:00Z",
                updatedAt: nil
            )
        ),
        goals: nil
    )
    .padding()
    .background(AppColors.background)
}
