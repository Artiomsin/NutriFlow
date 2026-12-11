import Foundation

struct UnitConversion {

    static let gramsPerOunce = 28.35
    static let mlPerFluidOunce = 29.5735
    static let kgPerPound = 0.45359237
    static let cmPerInch = 2.54
    static let kjPerKcal = 4.184
    static let nutritionFractionDigits = 1
    static let portionFractionDigits = 3

    /// Неразрывный пробел между числом и единицей измерения, чтобы
    /// SwiftUI не рвал строку (например «30,9 g» не превращался в
    /// «30,9» / «g» на узких карточках).
    private static let nbsp = "\u{00A0}"

    /// Resolves a unit symbol key (for example "kg" or "kcal") for a locale.
    /// Imperial symbols (oz, lb, fl oz) resolve through the catalog too.
    static func localizedUnitLabel(_ key: String, locale: Locale) -> String {
        AppLocalization.string( String.LocalizationValue(key), locale: locale)
    }

    /// Nutrition values persisted by food and goal APIs use PostgreSQL numeric(10, 1).
    static func roundedForNutritionStorage(_ value: Double) -> Double {
        let multiplier = pow(10, Double(nutritionFractionDigits))
        return ((value + Double.ulpOfOne) * multiplier).rounded() / multiplier
    }

    /// Canonical food portions use the same three-decimal rule as the API.
    static func roundedForGramStorage(_ value: Double) -> Double {
        let multiplier = pow(10, Double(portionFractionDigits))
        return ((value + Double.ulpOfOne) * multiplier).rounded() / multiplier
    }

    /// Accepts only the decimal precision and range that numeric(10, 1) can store.
    static func isValidNutritionInput(
        _ text: String,
        maximumFractionDigits: Int = nutritionFractionDigits
    ) -> Bool {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)

        guard parts.count <= 2,
              let integerPart = parts.first,
              integerPart.count <= 9,
              integerPart.allSatisfy(\.isNumber) else {
            return false
        }

        guard parts.count == 2 else { return true }

        let fractionalPart = parts[1]
        return fractionalPart.count <= maximumFractionDigits
            && fractionalPart.allSatisfy(\.isNumber)
    }

    static func isVolumeUnit(_ unit: String?) -> Bool {
        unit == "ml" || unit == "l"
    }

    static func displayUnit(
        for baseUnit: String,
        preferred: PreferredUnits,
        locale: Locale = AppLocale.current
    ) -> String {
        if isVolumeUnit(baseUnit) {
            return preferred.volume == .imperial
                ? localizedUnitLabel("fl oz", locale: locale)
                : localizedUnitLabel("ml", locale: locale)
        }

        return preferred.weight == .imperial
            ? localizedUnitLabel("oz", locale: locale)
            : localizedUnitLabel("g", locale: locale)
    }

    static func weightPickerLabel(
        for unit: PreferredUnits.WeightUnit
    ) -> LocalizedStringResource {
        switch unit {
        case .metric:
            "kg / g"
        case .imperial:
            "lb / oz"
        }
    }

    static func volumePickerLabel(
        for unit: PreferredUnits.VolumeUnit
    ) -> LocalizedStringResource {
        switch unit {
        case .metric:
            "L / ml"
        case .imperial:
            "fl oz"
        }
    }

    static func energyPickerLabel(
        for unit: PreferredUnits.EnergyUnit
    ) -> LocalizedStringResource {
        switch unit {
        case .kcal:
            "kcal"
        case .kj:
            "kJ"
        }
    }

    /// Formats values stored by food APIs with up to one fractional digit.
    static func formatNutritionValue(_ value: Double, locale: Locale = AppLocale.current) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...nutritionFractionDigits))
                .locale(locale)
        )
    }

    static func formatMetricValue(_ value: Double, locale: Locale = AppLocale.current) -> String {
        formatNutritionValue(value, locale: locale)
    }

    /// Formats a food portion in grams using the same precision as storage.
    static func formatGramValue(_ value: Double, locale: Locale = AppLocale.current) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...portionFractionDigits))
                .locale(locale)
        )
    }

    static func grams(fromOunces ounces: Double) -> Double {
        ounces * gramsPerOunce
    }

    static func ounces(fromGrams grams: Double) -> Double {
        grams / gramsPerOunce
    }

    /// Formats kilogram values with up to three fractional digits.
    static func formatKilogramValue(_ value: Double, locale: Locale = AppLocale.current) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...3))
                .locale(locale)
        )
    }

    /// Formats imperial values with up to three fractional digits.
    static func formatImperialValue(_ value: Double, locale: Locale = AppLocale.current) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...3))
                .locale(locale)
        )
    }

    static func formatAmount(grams: Double, unit: String, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        if isVolumeUnit(unit) {
            switch preferred.volume {
            case .imperial:
                return "\(formatImperialValue(grams / mlPerFluidOunce, locale: locale)) \(localizedUnitLabel("fl oz", locale: locale))"

            case .metric:
                if grams >= 1000 {
                    return "\(formatMetricValue(grams / 1000, locale: locale)) \(localizedUnitLabel("l", locale: locale))"
                }

                return "\(formatMetricValue(grams, locale: locale)) \(localizedUnitLabel("ml", locale: locale))"
            }
        }

        switch preferred.weight {
        case .imperial:
            let ounces = grams / gramsPerOunce

            if ounces >= 16 {
                return "\(formatImperialValue(ounces / 16, locale: locale))\(nbsp)\(localizedUnitLabel("lb", locale: locale))"
            }

            return "\(formatImperialValue(ounces, locale: locale))\(nbsp)\(localizedUnitLabel("oz", locale: locale))"

        case .metric:
            if grams >= 1000 {
                return "\(formatKilogramValue(grams / 1000, locale: locale))\(nbsp)\(localizedUnitLabel("kg", locale: locale))"
            }

            return "\(formatMetricValue(grams, locale: locale))\(nbsp)\(localizedUnitLabel("g", locale: locale))"
        }
    }

    static func formatAmount(grams: Int, unit: String, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        formatAmount(grams: Double(grams), unit: unit, preferred: preferred, locale: locale)
    }

    /// Formats a food portion without reducing metric grams to nutrition precision.
    static func formatPortionAmount(grams: Double, unit: String, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        guard !isVolumeUnit(unit), preferred.weight == .metric else {
            return formatAmount(grams: grams, unit: unit, preferred: preferred, locale: locale)
        }

        if grams >= 1000 {
            return "\(formatKilogramValue(grams / 1000, locale: locale)) \(localizedUnitLabel("kg", locale: locale))"
        }

        return "\(formatGramValue(grams, locale: locale)) \(localizedUnitLabel("g", locale: locale))"
    }

    static func formatMacro(grams: Double, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        formatAmount(grams: grams, unit: "g", preferred: preferred, locale: locale)
    }

    static func formatMacro(grams: Int, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        formatMacro(grams: Double(grams), preferred: preferred, locale: locale)
    }

    static func formatEnergy(kcal: Double, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        "\(formatEnergyValueText(kcal: kcal, preferred: preferred, locale: locale)) \(formatEnergyUnit(preferred: preferred, locale: locale))"
    }

    static func formatEnergyValueText(kcal: Double, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        formatMetricValue(formatEnergyValue(kcal: kcal, preferred: preferred), locale: locale)
    }

    static func formatEnergyValue(kcal: Double, preferred: PreferredUnits) -> Double {
        switch preferred.energy {
        case .kj:
            kcal * kjPerKcal
        case .kcal:
            kcal
        }
    }

    static func formatEnergy(kcal: Int, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        formatEnergy(kcal: Double(kcal), preferred: preferred, locale: locale)
    }

    static func formatEnergyValue(kcal: Int, preferred: PreferredUnits) -> Int {
        Int(formatEnergyValue(kcal: Double(kcal), preferred: preferred).rounded())
    }

    static func formatEnergyUnit(preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        switch preferred.energy {
        case .kj: localizedUnitLabel("kJ", locale: locale)
        case .kcal: localizedUnitLabel("kcal", locale: locale)
        }
    }

    private static let metersPerMile = 1609.344

    /// Distance follows the same metric/imperial choice as weight units.
    static func formatDistanceValueText(
        meters: Double,
        preferred: PreferredUnits,
        locale: Locale = AppLocale.current
    ) -> String {
        let value = preferred.weight == .imperial
            ? meters / metersPerMile
            : meters / 1000
        return value.formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )
    }

    static func formatDistanceUnit(preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        preferred.weight == .imperial ? "mi" : localizedUnitLabel("km", locale: locale)
    }

    /// User-entered value in the display unit -> canonical grams (or ml).
    static func grams(fromDisplay value: Double, baseUnit: String, preferred: PreferredUnits) -> Double {
        let canonicalValue: Double

        if isVolumeUnit(baseUnit) {
            canonicalValue = preferred.volume == .imperial ? value * mlPerFluidOunce : value
        } else {
            canonicalValue = preferred.weight == .imperial ? grams(fromOunces: value) : value
        }

        return roundedForGramStorage(canonicalValue)
    }

    /// Canonical grams (or ml) -> value in the display unit.
    static func displayValue(fromGrams grams: Double, baseUnit: String, preferred: PreferredUnits) -> Double {
        if isVolumeUnit(baseUnit) {
            return preferred.volume == .imperial ? grams / mlPerFluidOunce : grams
        }

        return preferred.weight == .imperial ? ounces(fromGrams: grams) : grams
    }

    /// Keeps converted display values precise enough to round-trip to stored grams.
    static func formatDisplayValue(_ value: Double, displayUnit: String, locale: Locale = AppLocale.current) -> String {
        switch displayUnit {
        case "oz", "lb", "fl oz":
            formatImperialValue(value, locale: locale)
        case "kg":
            formatKilogramValue(value, locale: locale)
        case "g":
            formatGramValue(value, locale: locale)
        default:
            formatNutritionValue(value, locale: locale)
        }
    }

    static func bodyWeightUnitLabel(preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        preferred.weight == .imperial ? localizedUnitLabel("lb", locale: locale) : localizedUnitLabel("kg", locale: locale)
    }

    static func bodyWeightToDisplay(kg: Double, preferred: PreferredUnits) -> Double {
        preferred.weight == .imperial ? kg / kgPerPound : kg
    }

    /// Converts a displayed body weight to the backend's canonical kilograms.
    static func bodyWeightToKg(_ value: Double, preferred: PreferredUnits) -> Double {
        let kilograms = preferred.weight == .imperial ? value * kgPerPound : value
        return (kilograms * 100).rounded() / 100
    }

    static func formatBodyWeight(kg: Double, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        let value = bodyWeightToDisplay(kg: kg, preferred: preferred)

        return preferred.weight == .imperial
            ? formatImperialValue(value, locale: locale)
            : formatKilogramValue(value, locale: locale)
    }

    /// Weekly body-weight pace in the preferred unit, e.g. "0.5 kg/week".
    /// Single source for pace labels so no call site hardcodes kg.
    static func formatWeeklyRate(
        kgPerWeek: Double,
        preferred: PreferredUnits,
        locale: Locale = AppLocale.current,
        signed: Bool = false
    ) -> String {
        let converted = bodyWeightToDisplay(kg: kgPerWeek, preferred: preferred)
        let sign = signed ? (converted > 0 ? "+" : converted < 0 ? "−" : "") : ""
        let value = abs(converted).formatted(
            .number
                .precision(.fractionLength(0...2))
                .locale(locale)
        )
        let unit = bodyWeightUnitLabel(preferred: preferred, locale: locale)
        return AppLocalization.string("\(sign)\(value) \(unit)/week", locale: locale)
    }

    static func heightUnitLabel(preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        preferred.weight == .imperial ? localizedUnitLabel("in", locale: locale) : localizedUnitLabel("cm", locale: locale)
    }

    static func heightToDisplay(cm: Double, preferred: PreferredUnits) -> Double {
        preferred.weight == .imperial ? cm / cmPerInch : cm
    }

    static func heightToCm(_ value: Double, preferred: PreferredUnits) -> Double {
        preferred.weight == .imperial ? value * cmPerInch : value
    }

    static func energyToKcal(_ value: Double, preferred: PreferredUnits) -> Double {
        preferred.energy == .kj ? value / kjPerKcal : value
    }

    /// Parses user-entered decimal text, tolerating comma as decimal separator.
    static func parseDecimal(_ text: String) -> Double? {
        guard !text.isEmpty else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// Canonical grams (or ml) for a user-entered display value, falling back when invalid.
    static func grams(fromText text: String, baseUnit: String, fallback: Double, preferred: PreferredUnits) -> Double {
        guard let value = parseDecimal(text), value > 0 else { return fallback }
        return grams(fromDisplay: value, baseUnit: baseUnit, preferred: preferred)
    }

    /// Macro amount in the display unit -> canonical grams (or ml).
    static func macroGrams(fromDisplay text: String, preferred: PreferredUnits) -> Double? {
        guard let value = parseDecimal(text) else { return nil }
        return preferred.weight == .imperial ? grams(fromOunces: value) : value
    }

    /// Macro grams -> display value.
    static func macroDisplay(grams: Double, preferred: PreferredUnits, locale: Locale = AppLocale.current) -> String {
        let value = preferred.weight == .imperial
            ? grams / gramsPerOunce
            : grams

        return preferred.weight == .imperial
            ? formatImperialValue(value, locale: locale)
            : formatNutritionValue(value, locale: locale)
    }

    /// Re-expresses a user-entered amount when the preferred unit system changes.
    static func convertWeightText(
        _ text: String,
        from old: PreferredUnits,
        to new: PreferredUnits,
        baseUnit: String = "g",
        locale: Locale = AppLocale.current
    ) -> String {
        let dimensionChanged = isVolumeUnit(baseUnit)
            ? old.volume != new.volume
            : old.weight != new.weight

        guard dimensionChanged, let value = parseDecimal(text) else {
            return text
        }

        let canonical = grams(fromDisplay: value, baseUnit: baseUnit, preferred: old)
        let display = displayValue(fromGrams: canonical, baseUnit: baseUnit, preferred: new)

        return formatDisplayValue(
            display,
            displayUnit: displayUnit(for: baseUnit, preferred: new),
            locale: locale
        )
    }

    /// Same as convertWeightText, for an energy value moving between kcal and kJ.
    static func convertEnergyText(
        _ text: String,
        from old: PreferredUnits,
        to new: PreferredUnits,
        locale: Locale = AppLocale.current
    ) -> String {
        guard old.energy != new.energy, let value = parseDecimal(text) else {
            return text
        }

        let kcal = energyToKcal(value, preferred: old)
        let display = new.energy == .kj ? kcal * kjPerKcal : kcal

        return formatMetricValue(display, locale: locale)
    }
}

