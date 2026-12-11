import Foundation

/// Resolves a catalog entry in the locale selected inside the app.
///
/// Foundation's direct String(localized:locale:) path can resolve through the
/// process-preferred language. Setting the resource locale explicitly keeps
/// model and view-model text in sync with SwiftUI's Environment locale.
enum AppLocalization {
    /// Resolves server-provided copy (canonical English sentences) through
    /// the catalog. Text already localized by the server has no catalog key
    /// and passes through unchanged, so this is safe before/after rollout.
    static func serverText(
        _ value: String,
        locale: Locale = AppLocale.current
    ) -> String {
        string(String.LocalizationValue(value), locale: locale)
    }

    static func string(
        _ value: String.LocalizationValue,
        locale: Locale = AppLocale.current
    ) -> String {
        var resource = LocalizedStringResource(value)
        resource.locale = locale
        return String(localized: resource)
    }
}