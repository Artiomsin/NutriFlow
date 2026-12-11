import Foundation

/// Locale selected in Settings.
///
/// `system` follows the device; `en`/`ru` override it so every formatter,
/// unit label and date style resolves in the language chosen in the app.
/// Views should still prefer `@Environment(\.locale)`; this is the default
/// for shared formatting helpers so no call site silently falls back to the
/// device language.
enum AppLocale {
    static var current: Locale {
        PreferencesStore.shared.appLanguage.locale
    }
}
