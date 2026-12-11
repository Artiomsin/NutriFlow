import Foundation

enum ProblemParameter: Decodable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case boolean(Bool)

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .boolean(value)
        } else {
            throw DecodingError.typeMismatch(
                ProblemParameter.self,
                .init(codingPath: decoder.codingPath, debugDescription: "Expected a scalar problem parameter.")
            )
        }
    }
}

enum ProblemType: String, Sendable {
    case invalidRequest = "https://api.nutriflow.app/problems/invalid-request"
    case validationFailed = "https://api.nutriflow.app/problems/validation-failed"
    case unauthorized = "https://api.nutriflow.app/problems/unauthorized"
    case forbidden = "https://api.nutriflow.app/problems/forbidden"
    case notFound = "https://api.nutriflow.app/problems/not-found"
    case conflict = "https://api.nutriflow.app/problems/conflict"
    case requestTimeout = "https://api.nutriflow.app/problems/request-timeout"
    case rateLimited = "https://api.nutriflow.app/problems/rate-limited"
    case foodAnalysisQuotaExceeded = "https://api.nutriflow.app/problems/food-analysis-quota-exceeded"
    case serverError = "https://api.nutriflow.app/problems/server-error"
    case serviceUnavailable = "https://api.nutriflow.app/problems/service-unavailable"
}

struct FieldProblem: Decodable, Equatable, Sendable {
    let field: String
    let code: String
}

struct ProblemDetails: Decodable, Equatable, Sendable {
    let type: String
    /// Server copy is diagnostic only; user-facing copy comes from the stable code.
    let title: String
    let status: Int
    let detail: String?
    let code: String?
    let parameters: [String: ProblemParameter]?
    let instance: String?
    let fieldErrors: [FieldProblem]

    private enum CodingKeys: String, CodingKey {
        case type
        case title
        case status
        case detail
        case code
        case parameters
        case instance
        case fieldErrors
    }

    var problemType: ProblemType? {
        ProblemType(rawValue: type)
    }

    var requestId: String? {
        guard let instance else { return nil }
        return instance.replacingOccurrences(of: "urn:uuid:", with: "")
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try container.decode(Int.self, forKey: .status)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        code = try container.decodeIfPresent(String.self, forKey: .code)
        parameters = try container.decodeIfPresent([String: ProblemParameter].self, forKey: .parameters)
        instance = try container.decodeIfPresent(String.self, forKey: .instance)
        fieldErrors = try container.decodeIfPresent(
            [FieldProblem].self,
            forKey: .fieldErrors
        ) ?? []
    }
}