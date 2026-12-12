
import Foundation

/// One volume rule shared by manual tracking, scan results and barcode water.
/// The API and the database enforce the same 1...3000 ml range.
enum WaterLimits {
    static let minMl = 1
    static let maxMl = 3_000

    static func clamp(_ amountMl: Int) -> Int {
        min(max(amountMl, minMl), maxMl)
    }
}

struct CreateWaterRequest: Codable, Sendable {
    let amountMl: Int
    let date: String?
}

struct WaterEntry: Codable, Identifiable, Sendable {

    let id: String
    let userId: String
    let amountMl: Int

    let createdAt: String
    let updatedAt: String?
}
