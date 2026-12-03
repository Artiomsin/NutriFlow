import Foundation

enum TrendType: String, Codable, Sendable {
    case increasing
    case decreasing
    case stable
    case insufficientData = "insufficient_data"
}

struct AnalyticsResponse: Codable, Sendable {
    let period: String
    let fromDate: String
    let toDate: String

    let averageCalories: Double
    let averageProtein: Double
    let averageFat: Double
    let averageCarbs: Double
    let averageWater: Int

    let goalCalories: Double?
    let goalCaloriesPct: Int?
    let goalProtein: Double?
    let goalProteinPct: Int?
    let goalFat: Double?
    let goalFatPct: Int?
    let goalCarbs: Double?
    let goalCarbsPct: Int?
    let goalWater: Int?
    let goalWaterPct: Int?

    let avgSteps: Int?
    let avgActiveCalories: Int?
    let goalSteps: Int?
    let goalStepsPct: Int?
    let goalActiveCalories: Int?
    let goalActiveCaloriesPct: Int?
    let sleepTotalNights: Int?
    // Optional so previously cached responses still decode.
    var sleepNightsTracked: Int? = nil
    let sleepNightsInRange: Int?
    let workoutsDone: Int?
    let workoutMinutes: Int?

    let daysTracked: Int
    let totalDays: Int

    // Optional so previously cached responses still decode.
    var foodDaysTracked: Int? = nil
    var waterDaysTracked: Int? = nil
    var activityDaysTracked: Int? = nil

    let streak: Int
    let streakStart: String?
    let trend: TrendType

    let daily: [AnalyticsDay]
}

struct AnalyticsDay: Codable, Sendable {
    let date: String
    let calories: Double
    let protein: Double
    let fat: Double
    let carbs: Double
    let water: Int

    let caloriesPct: Int?
    let proteinPct: Int?
    let fatPct: Int?
    let carbsPct: Int?
    let waterPct: Int?
}

extension AnalyticsResponse {
    /// Placeholder payload for a period with no tracked data. Progress rings
    /// still need to render, so every metric exists and resolves to 0%.
    static func zero(
        period: String,
        fromDate: String,
        toDate: String
    ) -> AnalyticsResponse {
        AnalyticsResponse(
            period: period,
            fromDate: fromDate,
            toDate: toDate,
            averageCalories: 0,
            averageProtein: 0,
            averageFat: 0,
            averageCarbs: 0,
            averageWater: 0,
            goalCalories: nil,
            goalCaloriesPct: nil,
            goalProtein: nil,
            goalProteinPct: nil,
            goalFat: nil,
            goalFatPct: nil,
            goalCarbs: nil,
            goalCarbsPct: nil,
            goalWater: nil,
            goalWaterPct: nil,
            avgSteps: 0,
            avgActiveCalories: 0,
            goalSteps: nil,
            goalStepsPct: nil,
            goalActiveCalories: nil,
            goalActiveCaloriesPct: nil,
            sleepTotalNights: 0,
            sleepNightsTracked: 0,
            sleepNightsInRange: 0,
            workoutsDone: 0,
            workoutMinutes: 0,
            daysTracked: 0,
            totalDays: 0,
            foodDaysTracked: 0,
            waterDaysTracked: 0,
            activityDaysTracked: 0,
            streak: 0,
            streakStart: nil,
            trend: .insufficientData,
            daily: []
        )
    }

    // Fallbacks keep old cached payloads (without the new flags) working.
    var hasFoodData: Bool {
        if let foodDaysTracked { return foodDaysTracked > 0 }
        return daily.contains {
            $0.calories > 0 || $0.protein > 0 || $0.fat > 0 || $0.carbs > 0
        }
    }

    var hasWaterData: Bool {
        if let waterDaysTracked { return waterDaysTracked > 0 }
        return daily.contains { $0.water > 0 }
    }

    var hasStepsData: Bool {
        if let activityDaysTracked { return activityDaysTracked > 0 }
        return (avgSteps ?? 0) > 0
    }

    var hasActiveCaloriesData: Bool {
        if let activityDaysTracked { return activityDaysTracked > 0 }
        return (avgActiveCalories ?? 0) > 0
    }

    var hasAnyActivityData: Bool {
        if let activityDaysTracked { return activityDaysTracked > 0 }
        return (avgSteps ?? 0) > 0 || (avgActiveCalories ?? 0) > 0
    }

    var hasSleepData: Bool {
        (sleepNightsTracked ?? 0) > 0
    }
}
