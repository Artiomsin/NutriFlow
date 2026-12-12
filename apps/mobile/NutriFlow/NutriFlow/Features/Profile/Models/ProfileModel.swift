import Foundation

struct PreferredUnits: Codable, Sendable, Equatable {
    var weight: WeightUnit
    var volume: VolumeUnit
    var energy: EnergyUnit

    enum WeightUnit: String, Codable, CaseIterable, Sendable {
        case metric, imperial
        var display: String {
            switch self {
            case .metric: "Metric (g/kg)"
            case .imperial: "Imperial (oz/lb)"
            }
        }
    }

    enum VolumeUnit: String, Codable, CaseIterable, Sendable {
        case metric, imperial
        var display: String {
            switch self {
            case .metric: "Metric (ml/l)"
            case .imperial: "Imperial (fl oz)"
            }
        }
    }

    enum EnergyUnit: String, Codable, CaseIterable, Sendable {
        case kcal, kj
        var display: String {
            switch self {
            case .kcal: "Kilocalories (kcal)"
            case .kj: "Kilojoules (kJ)"
            }
        }
    }

    static let `default` = PreferredUnits(weight: .metric, volume: .metric, energy: .kcal)
}

enum Gender: String, Codable, CaseIterable, Sendable {
    case male
    case female

    var displayName: LocalizedStringResource {
        switch self {
        case .male: "Male"
        case .female: "Female"
        }
    }
}

struct UserProfile: Codable, Identifiable, Sendable {
    let id: String
    let userId: String
    let email: String?
    let firstName: String?
    let lastName: String?
    let weight: Double?
    let height: Int?
    let age: Int?
    let gender: Gender?
    let goal: Goal?
    var targetWeightKg: Double? = nil
    var targetWeightMinKg: Double? = nil
    var targetWeightMaxKg: Double? = nil
    var weeklyRateKg: Double? = nil
    var targetDate: String? = nil
    var goalStartedAt: String? = nil
    let activityLevel: ActivityLevel?
    let preferredUnits: PreferredUnits?
    let timeZone: String?
    let createdAt: String?
    let updatedAt: String?
}

enum Goal: String, Codable, CaseIterable, Sendable {
    case lose
    case gain
    case maintain

    var displayName: LocalizedStringResource {
        switch self {
        case .lose: "Lose"
        case .gain: "Gain"
        case .maintain: "Maintain"
        }
    }
}

enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case low
    case medium
    case high

    var displayName: LocalizedStringResource {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

struct CreateProfileRequest: Encodable, Sendable {
    let weight: Double
    let height: Int
    let age: Int
    let gender: Gender
    let goal: Goal
    let activityLevel: ActivityLevel
    let preferredUnits: PreferredUnits?
    let timeZone: String
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let goalStartedAt: String?

    init(
        weight: Double,
        height: Int,
        age: Int,
        gender: Gender,
        goal: Goal,
        activityLevel: ActivityLevel,
        preferredUnits: PreferredUnits?,
        targetWeightKg: Double? = nil,
        targetWeightMinKg: Double? = nil,
        targetWeightMaxKg: Double? = nil,
        weeklyRateKg: Double? = nil,
        targetDate: String? = nil,
        goalStartedAt: String? = nil
    ) {
        self.weight = weight
        self.height = height
        self.age = age
        self.gender = gender
        self.goal = goal
        self.activityLevel = activityLevel
        self.preferredUnits = preferredUnits
        self.timeZone = TimeZone.current.identifier
        self.targetWeightKg = targetWeightKg
        self.targetWeightMinKg = targetWeightMinKg
        self.targetWeightMaxKg = targetWeightMaxKg
        self.weeklyRateKg = weeklyRateKg
        self.targetDate = targetDate
        self.goalStartedAt = goalStartedAt
    }
}

struct UpdateProfileRequest: Encodable, Sendable {
    let height: Int?
    let age: Int?
    let gender: Gender?
    let goal: Goal?
    let activityLevel: ActivityLevel?
    let preferredUnits: PreferredUnits?
    let timeZone: String?
}

struct UpdateUserRequest: Codable, Sendable {
    let email: String?
    let password: String?
    let firstName: String?
    let lastName: String?
}

struct UpdateGoalPlanRequest: Encodable, Sendable {
    let goal: Goal?
    let targetWeightKg: Double?
    let targetWeightMinKg: Double?
    let targetWeightMaxKg: Double?
    let weeklyRateKg: Double?
    let targetDate: String?
    let goalStartedAt: String?

    private enum CodingKeys: String, CodingKey {
        case goal
        case targetWeightKg
        case targetWeightMinKg
        case targetWeightMaxKg
        case weeklyRateKg
        case targetDate
        case goalStartedAt
    }

    /// Goal-plan saving is a full replacement, not a patch. Encode `nil` as
    /// JSON `null` so clearing an optional value also clears it on the API.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(goal, forKey: .goal)
        try container.encode(targetWeightKg, forKey: .targetWeightKg)
        try container.encode(targetWeightMinKg, forKey: .targetWeightMinKg)
        try container.encode(targetWeightMaxKg, forKey: .targetWeightMaxKg)
        try container.encode(weeklyRateKg, forKey: .weeklyRateKg)
        try container.encode(targetDate, forKey: .targetDate)
        try container.encode(goalStartedAt, forKey: .goalStartedAt)
    }
}
