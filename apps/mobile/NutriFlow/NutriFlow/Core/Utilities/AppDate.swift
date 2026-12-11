import Foundation

/// Calendar helpers anchored to the user's profile time zone.
///
/// The API stores entries and resolves goal versions by calendar day in this
/// zone, so every date string and day-level comparison on the client must use
/// the same calendar. Reading `TimeZone.current` here would silently shift days
/// whenever the device zone differs from the profile zone, for example when the
/// person keeps a fixed time zone while travelling.
enum AppDate {
    /// Time zone configured in the profile, mirrored in `PreferencesStore`.
    static var timeZone: TimeZone {
        TimeZone(identifier: PreferencesStore.shared.timeZone) ?? .current
    }

    /// Gregorian calendar in the profile time zone.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLocale.current
        calendar.timeZone = timeZone
        return calendar
    }

    /// Formatter for the `yyyy-MM-dd` strings exchanged with the API.
    ///
    /// Created per call because the profile time zone can change while the app
    /// is running (manual setting or automatic travel updates).
    static func dateOnlyFormatter() -> DateFormatter {
        makeFormatter("yyyy-MM-dd", locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Formatter for human-readable labels, still anchored to the profile zone.
    /// Pass the view's environment locale so in-app language switching applies.
    static func displayFormatter(_ template: String, locale: Locale = AppLocale.current) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    static func formatTime(_ iso: String, locale: Locale = AppLocale.current) -> String {
        guard let date = parseISO(iso) else { return String(iso.dropFirst(11).prefix(5)) }
        return displayFormatter("HH:mm", locale: locale).string(from: date)
    }

    static func formatDate(_ iso: String, format: String, locale: Locale = AppLocale.current) -> String {
        guard let date = parseISO(iso) else { return iso }
        return displayFormatter(format, locale: locale).string(from: date)
    }

    /// Parses an ISO 8601 timestamp returned by the API.
    ///
    /// Timestamps arrive with fractional seconds from Postgres, but some
    /// endpoints omit them, so both shapes are accepted.
    static func parseISO(_ iso: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: iso) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: iso)
    }

    private static func makeFormatter(
        _ format: String,
        locale: Locale
    ) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        formatter.timeZone = timeZone
        return formatter
    }
}
