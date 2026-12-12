
import SwiftUI

/// User-facing copy for an error. Stored as `Text` built from localized
/// literals so the presentation follows the environment locale (including
/// the in-app language switcher) instead of the device locale at init time.
struct ErrorPresentation {
    let title: Text
    let message: Text
    let allowsRetry: Bool

    init(error: AppError) {
        switch error {
        case .offline:
            title = Text("error.offline.title")
            message = Text("error.offline.message")
            allowsRetry = true
        case .timeout:
            title = Text("error.timeout.title")
            message = Text("error.timeout.message")
            allowsRetry = true
        case .secureConnectionFailed:
            title = Text("error.secure_connection.title")
            message = Text("error.secure_connection.message")
            allowsRetry = true
        case .unauthorized:
            title = Text("error.unauthorized.title")
            message = Text("error.unauthorized.message")
            allowsRetry = false
        case .sessionExpired:
            title = Text("error.session_expired.title")
            message = Text("error.session_expired.message")
            allowsRetry = false
        case .forbidden:
            title = Text("error.forbidden.title")
            message = Text("error.forbidden.message")
            allowsRetry = false
        case .notFound:
            title = Text("error.not_found.title")
            message = Text("error.not_found.message")
            allowsRetry = false
        case .conflict:
            title = Text("error.conflict.title")
            message = Text("error.conflict.message")
            allowsRetry = true
        case .rateLimited:
            title = Text("error.rate_limited.title")
            message = Text("error.rate_limited.message")
            allowsRetry = true
        case .foodAnalysisQuotaExceeded:
            title = Text("error.analysis_quota.title")
            message = Text("error.analysis_quota.message")
            allowsRetry = false
        case .serverUnavailable:
            title = Text("error.server_unavailable.title")
            message = Text("error.server_unavailable.message")
            allowsRetry = true
        case .invalidRequest:
            title = Text("error.invalid_request.title")
            message = Text("error.invalid_request.message")
            allowsRetry = true
        case .invalidResponse:
            title = Text("error.invalid_response.title")
            message = Text("error.invalid_response.message")
            allowsRetry = true
        case .decoding:
            title = Text("error.decoding.title")
            message = Text("error.decoding.message")
            allowsRetry = true
        case .validation(let message):
            title = Text("error.validation.title")
            self.message = Text(verbatim: message)
            allowsRetry = false
        case .serverProblem(let problem):
            title = Text(problem.title)
            message = Text(problem.message)
            allowsRetry = false
        case .partialSave(let succeeded, let total, let failedNames):
            title = Text("Saved \(succeeded) of \(total)")
            if failedNames.isEmpty {
                message = Text("error.partial_save.message")
            } else {
                message = Text("Not saved: \(failedNames.joined(separator: ", ")).")
            }
            allowsRetry = false
        case .permissionDenied:
            title = Text("error.permission_denied.title")
            message = Text("error.permission_denied.message")
            allowsRetry = true
        case .storage:
            title = Text("error.storage.title")
            message = Text("error.storage.message")
            allowsRetry = false
        case .cancelled:
            title = Text("error.cancelled.title")
            message = Text("error.cancelled.message")
            allowsRetry = false
        case .unknown:
            title = Text("error.unknown.title")
            message = Text("error.unknown.message")
            allowsRetry = true
        }
    }
}
