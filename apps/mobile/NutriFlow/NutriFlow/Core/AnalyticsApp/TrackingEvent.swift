import Foundation

enum TrackingEvent {
    case appLaunched
    case appForeground
    case appBackground
    case loggedIn
    case registered
    case loggedOut
    case screenView(screen: String)
    case waterDetected(count: Int, totalMl: Int)
    case trackingTypeOverridden(from: String, to: String)
    case scanResultTruncated(shown: Int)
    case partialSave(succeeded: Int, total: Int)
    case barcodeNotFound(barcode: String)

    var name: String {
        switch self {
        case .appLaunched:              return "app_launched"
        case .appForeground:            return "app_foreground"
        case .appBackground:            return "app_background"
        case .loggedIn:                 return "logged_in"
        case .registered:               return "registered"
        case .loggedOut:                return "logged_out"
        case .screenView:               return "screen_view"
        case .waterDetected:            return "water_detected"
        case .trackingTypeOverridden:   return "tracking_type_overridden"
        case .scanResultTruncated:      return "scan_result_truncated"
        case .partialSave:              return "partial_save"
        case .barcodeNotFound:          return "barcode_not_found"
        }
    }

    var properties: [String: any Sendable]? {
        switch self {
        case .screenView(let screen):
            return ["screen": screen]
        case .waterDetected(let count, let totalMl):
            return ["count": count, "total_ml": totalMl]
        case .trackingTypeOverridden(let from, let to):
            return ["from": from, "to": to]
        case .scanResultTruncated(let shown):
            return ["shown": shown]
        case .partialSave(let succeeded, let total):
            return ["succeeded": succeeded, "total": total]
        case .barcodeNotFound(let barcode):
            return ["barcode": barcode]
        default:
            return nil
        }
    }
}
