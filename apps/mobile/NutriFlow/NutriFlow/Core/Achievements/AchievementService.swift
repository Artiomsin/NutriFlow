import Foundation

struct AchievementService: Sendable {

    func dailyID(_ prefix: String, date: Date = .now) -> String {
        "\(prefix)_\(Achievement.dayFormatter.string(from: date))"
    }

    func checkWater(totalMl: Int, goalMl: Int) -> [Achievement] {
        guard goalMl > 0, totalMl >= goalMl else { return [] }
        return [
            Achievement(
                id: dailyID("water"),
                title: AppLocalization.string("Daily water goal reached"),
                body: AppLocalization.string("You drank \(totalMl) ml of \(goalMl) ml. Great job!")
            )
        ]
    }

    func checkSteps(_ steps: Int, goal: Int) -> [Achievement] {
        guard goal > 0, steps >= goal else { return [] }
        return [
            Achievement(
                id: dailyID("steps"),
                title: AppLocalization.string("Daily step goal reached"),
                body: AppLocalization.string("\(steps) of \(goal) steps. Keep it up!")
            )
        ]
    }

    func checkActiveCalories(_ kcal: Double, goal: Int) -> [Achievement] {
        guard goal > 0, kcal >= Double(goal) else { return [] }
        return [
            Achievement(
                id: dailyID("active_calories"),
                title: AppLocalization.string("Active calorie goal reached"),
                body: AppLocalization.string("\(UnitConversion.formatNutritionValue(kcal)) of \(goal) kcal. Great activity!")
            )
        ]
    }

    func checkCalories(consumed: Int, goal: Int) -> [Achievement] {
        guard goal > 0, consumed >= goal else { return [] }

        return [
            Achievement(
                id: dailyID("nutrition"),
                title: AppLocalization.string("Nutrition goal reached"),
                body: AppLocalization.string("\(consumed) kcal with a daily goal of \(goal) kcal.")
            )
        ]
    }
    
    
    func weeklyID(_ prefix: String, date: Date = .now) -> String {
        let year = AppDate.calendar.component(.yearForWeekOfYear, from: date)
        let week = AppDate.calendar.component(.weekOfYear, from: date)
        return "\(prefix)_\(year)-W\(week)"
    }
    
    func checkWorkouts(count: Int, goal: Int) -> [Achievement] {
        guard goal > 0, count >= goal else { return [] }
        return [Achievement(
            id: weeklyID("workouts"),
            title: AppLocalization.string("Weekly workout goal reached"),
            body: AppLocalization.string("\(count) of \(goal) workouts. Awesome!")
        )]
    }

    func checkWorkoutMinutes(minutes: Int, goal: Int) -> [Achievement] {
        guard goal > 0, minutes >= goal else { return [] }
        return [Achievement(
            id: weeklyID("workout_minutes"),
            title: AppLocalization.string("Weekly workout minutes goal reached"),
            body: AppLocalization.string("\(minutes) of \(goal) min this week.")
        )]
    }

    func checkSleep(minutes: Int, minGoal: Int, maxGoal: Int) -> [Achievement] {
        guard minGoal > 0, minutes >= minGoal else { return [] }
        return [Achievement(
            id: dailyID("sleep"),
            title: AppLocalization.string("Sleep goal reached"),
            body: AppLocalization.string("\(minutes / 60) h \(minutes % 60) min of sleep.")
        )]
        
    }
}
