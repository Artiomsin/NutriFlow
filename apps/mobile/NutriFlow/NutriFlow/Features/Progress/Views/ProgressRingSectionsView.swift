import SwiftUI

struct ProgressRingSectionsView: View {
    let primaryNutrition: [ProgressRingItem]
    let macroNutrients: [ProgressRingItem]
    let dailyActivity: [ProgressRingItem]
    let trainingAndRecovery: [ProgressRingItem]

    var body: some View {
        VStack(spacing: 16) {
            ProgressRingSectionView(
                title: "Nutrition",
                firstGroupTitle: "Primary goals",
                firstGroupItems: primaryNutrition,
                secondGroupTitle: "Macronutrients",
                secondGroupItems: macroNutrients
            )

            ProgressRingSectionView(
                title: "Activity",
                firstGroupTitle: "Daily Activity",
                firstGroupItems: dailyActivity,
                secondGroupTitle: "Training & Recovery",
                secondGroupItems: trainingAndRecovery
            )
        }
    }
}

#Preview("Progress rings") {
    ProgressRingSectionsView(
        primaryNutrition: [
            ProgressRingItem(icon: "flame.fill", color: .orange, title: "Calories", pct: 89, source: "preview"),
            ProgressRingItem(icon: "drop.fill", color: .cyan, title: "Water", pct: 67, source: "preview")
        ],
        macroNutrients: [
            ProgressRingItem(icon: "bolt.fill", color: .indigo, title: "Protein", pct: 60, source: "preview"),
            ProgressRingItem(icon: "drop.degreesign.fill", color: .green, title: "Fat", pct: 77, source: "preview"),
            ProgressRingItem(icon: "leaf.arrow.circlepath", color: .purple, title: "Carbs", pct: 60, source: "preview")
        ],
        dailyActivity: [
            ProgressRingItem(icon: "figure.walk", color: .blue, title: "Steps", pct: 86, source: "preview"),
            ProgressRingItem(icon: "flame.fill", color: .pink, title: "Active kcal", pct: 86, source: "preview")
        ],
        trainingAndRecovery: [
            ProgressRingItem(icon: "dumbbell.fill", color: .green, title: "Workouts", pct: 60, source: "preview"),
            ProgressRingItem(icon: "clock.fill", color: .mint, title: "Workout min", pct: 90, source: "preview"),
            ProgressRingItem(icon: "moon.zzz.fill", color: .teal, title: "Sleep", pct: 57, source: "preview")
        ]
    )
    .padding()
    .background(AppColors.background)
}
