import Foundation

/// Turns stable API validation codes into localized form copy.
///
/// Keep this mapping small and total: an unknown code must still produce a
/// usable message instead of leaking the raw code into the UI.
enum FormErrorMapper {
    static func fieldErrors(from problems: [FieldProblem]) -> FormFieldErrors {
        var errors = FormFieldErrors()

        for problem in problems {
            let field = problem.field
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !field.isEmpty else { continue }

            errors.set(message(for: FieldProblem(field: field, code: problem.code)), for: field)
        }

        return errors
    }

    static func message(for code: String) -> LocalizedStringResource {
        let normalized = code
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        guard let code = FieldErrorCode(rawValue: normalized) else {
            return unknownMessage
        }

        switch code {
        case .required:
            return "form.error.required"
        case .invalidEmail:
            return "form.error.invalid_email"
        case .invalidFormat, .invalidType:
            return "form.error.invalid_format"
        case .invalidValue:
            return "form.error.invalid_value"
        case .alreadyExists:
            return "form.error.already_exists"
        case .tooShort:
            return "form.error.too_short"
        case .tooLong:
            return "form.error.too_long"
        case .outOfRange:
            return "form.error.out_of_range"
        case .unknownField:
            return "form.error.unknown_field"
        case .weeklyRateMustBePositive:
            return "Choose a weekly pace greater than 0."
        case .targetDateInPast:
            return "Choose today or a future date."
        case .targetDateMustBeAfterGoalStart:
            return "Choose a date after the start of this goal."
        case .targetWeightRequiredForDate:
            return "Set a target weight before choosing a target date."
        case .targetWeightMustBeLowerThanCurrent:
            return "For losing weight, choose a target below your current weight."
        case .targetWeightMustBeHigherThanCurrent:
            return "For gaining weight, choose a target above your current weight."
        case .maintainRangePairRequired:
            return "Enter both the lower and upper maintenance limits."
        case .maintainRangeOrderInvalid:
            return "The upper maintenance limit must be greater than the lower limit."
        case .maintainRangeWidthOutOfRange:
            return "Make the maintenance range 0.5–10 kg wide."
        case .maintainRangeTooFarFromCurrent:
            return "Keep the maintenance range within 15 kg of your current weight."
        case .targetWeightOutsideMaintainRange:
            return "Keep the target weight inside the maintenance range."
        case .targetWeightTooFarFromCurrent:
            return "Keep the maintenance target within 10 kg of your current weight."
        case .maintainRangeNotAllowed:
            return "A maintenance range is available only for a maintain goal."
        case .goalRequiredForNewCycle:
            return "Choose a direction for the new goal."
        case .goalChangeRequiresNewCycle:
            return "Changing direction starts a new goal cycle."
        case .tempoAdjustmentRequired:
            return "Change the pace, date, or target weight to adjust this goal."
        }
    }

    /// Adds the missing context that the current API contract does not carry in
    /// `FieldProblem` (it contains only a field name and stable error code).
    /// Keep required errors generic: they already explain the action clearly.
    static func message(for problem: FieldProblem) -> LocalizedStringResource {
        let code = problem.code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let usesFieldRangeCopy = [
            FieldErrorCode.outOfRange.rawValue,
            FieldErrorCode.invalidFormat.rawValue,
            FieldErrorCode.invalidType.rawValue,
            FieldErrorCode.invalidValue.rawValue
        ].contains(code)

        guard usesFieldRangeCopy else {
            return message(for: problem.code)
        }

        switch problem.field.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "weight":
            return "Enter a weight between \(displayWeight(20)) and \(displayWeight(400))."
        case "height":
            return "Enter a height between 80 and 250 cm."
        case "age":
            return "Enter an age between 13 and 120."
        case "targetWeightKg":
            return "Enter a target between \(displayWeight(20)) and \(displayWeight(400)) that matches your selected direction."
        case "targetWeightMinKg", "targetWeightMaxKg":
            return "Enter both limits between \(displayWeight(20)) and \(displayWeight(400)). The range must be 0.5–10 kg wide."
        case "weeklyRateKg":
            return "Enter a pace between \(displayWeight(0.1)) and \(displayWeight(2)) per week."
        case "targetDate":
            return "Choose a date at least 14 days from today."
        default:
            return message(for: problem.code)
        }
    }

    private static func displayWeight(_ kilograms: Double) -> String {
        let units = PreferencesStore.shared.preferredUnits
        let value = UnitConversion.formatBodyWeight(kg: kilograms, preferred: units)
        let unit = UnitConversion.bodyWeightUnitLabel(preferred: units)
        return "\(value) \(unit)"
    }

    private static var unknownMessage: LocalizedStringResource {
        "form.error.unknown"
    }
}
