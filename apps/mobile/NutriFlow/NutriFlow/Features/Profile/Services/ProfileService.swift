import Foundation

final class ProfileService: ProfileServiceProtocol, Sendable {

    private let client: HTTPClient

    init(client: HTTPClient) {
        self.client = client
    }

    func getMyProfile() async throws -> UserProfile {
        let request = APIRequest<NeverBody>(
            path: ProfileEndpoints.getMyProfile,
            method: .GET
        )
        return try await client.send(request)
    }

    func createProfile(weight: Double, height: Int, age: Int, gender: Gender, goal: Goal, activityLevel: ActivityLevel, preferredUnits: PreferredUnits? = nil, goalPlan: UpdateGoalPlanRequest? = nil) async throws -> UserProfile {
        let request = APIRequest(
            path: ProfileEndpoints.createProfile,
            method: .POST,
            body: CreateProfileRequest(
                weight: weight,
                height: height,
                age: age,
                gender: gender,
                goal: goal,
                activityLevel: activityLevel,
                preferredUnits: preferredUnits,
                targetWeightKg: goalPlan?.targetWeightKg,
                targetWeightMinKg: goalPlan?.targetWeightMinKg,
                targetWeightMaxKg: goalPlan?.targetWeightMaxKg,
                weeklyRateKg: goalPlan?.weeklyRateKg,
                targetDate: goalPlan?.targetDate,
                goalStartedAt: goalPlan?.goalStartedAt
            )
        )
        return try await client.send(request)
    }

    func updateMyProfile(height: Int?, age: Int?, gender: Gender?, goal: Goal?, activityLevel: ActivityLevel?, preferredUnits: PreferredUnits? = nil) async throws -> UserProfile {
        let request = APIRequest(
            path: ProfileEndpoints.updateMyProfile,
            method: .PUT,
            body: UpdateProfileRequest(
                height: height,
                age: age,
                gender: gender,
                goal: goal,
                activityLevel: activityLevel,
                preferredUnits: preferredUnits,
                timeZone: nil
            )
        )
        return try await client.send(request)
    }

    func updateGoalPlan(_ request: UpdateGoalPlanRequest) async throws -> UserProfile {
        let apiRequest = APIRequest(
            path: ProfileEndpoints.updateMyProfile,
            method: .PUT,
            body: request
        )
        return try await client.send(apiRequest)
    }

    func updateTimeZone(_ timeZone: String) async throws {
        struct TimeZoneRequest: Encodable, Sendable {
            let timeZone: String
        }

        let request = APIRequest(
            path: ProfileEndpoints.updateTimeZone,
            method: .PUT,
            body: TimeZoneRequest(timeZone: timeZone)
        )
        _ = try await client.send(request) as UserProfile
    }

    func deleteMyProfile() async throws {
        let request = APIRequest<NeverBody>(
            path: ProfileEndpoints.deleteMyProfile,
            method: .DELETE
        )
        try await client.sendVoid(request)
    }

    func getWeightLogs(from: String?, to: String?) async throws -> [WeightLog] {
        var query: [URLQueryItem] = []
        if let from {
            query.append(URLQueryItem(name: "from", value: from))
        }
        if let to {
            query.append(URLQueryItem(name: "to", value: to))
        }
        let request = APIRequest<NeverBody>(
            path: WeightLogEndpoints.list,
            method: .GET,
            queryItems: query
        )
        return try await client.send(request)
    }

    func recordWeight(weightKg: Double, date: String) async throws -> WeightLog {
        struct RecordWeightRequest: Encodable, Sendable {
            let weightKg: Double
            let date: String
        }

        let request = APIRequest(
            path: WeightLogEndpoints.create,
            method: .POST,
            body: RecordWeightRequest(weightKg: weightKg, date: date)
        )
        return try await client.send(request)
    }

    func deleteWeightLog(date: String) async throws {
        let request = APIRequest<NeverBody>(
            path: WeightLogEndpoints.delete(date: date),
            method: .DELETE
        )
        try await client.sendVoid(request)
    }
}
