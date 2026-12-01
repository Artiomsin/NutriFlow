import Foundation

enum FitnessGoalKind {
    case steps
    case activeCalories
    case sleep
    case workouts
    case workoutMinutes
}

struct FitnessGoalRowData {
    let kind: FitnessGoalKind
    let goal: Int
    // Exact period goal (weekly goals scaled to the period length).
    let goalValue: Double
    let value: Int
    let unit: String
    let show: Bool
    let valueText: String?

    var percent: Int {
        guard goalValue > 0 else { return 0 }
        return Int((Double(value) / goalValue * 100).rounded())
    }
}