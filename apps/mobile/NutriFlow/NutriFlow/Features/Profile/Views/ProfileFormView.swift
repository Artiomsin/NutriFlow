import Foundation
import SwiftUI

private enum ProfileField: Hashable {
    case weight
    case height
    case age
    case targetWeight
    case maintainMin
    case maintainMax
    case weeklyRate
}

struct ProfileOnboardingView: View {
    @Bindable var viewModel: ProfileViewModel
    @Bindable var reviewViewModel: InitialPlanReviewViewModel

    @State private var step: ProfileStep = .about
    @State private var previewDraft: GoalsPreviewDraftRequest?
    @State private var isTransitioning = false

    @FocusState private var focusedField: ProfileField?

    @Environment(\.locale) private var locale

    private enum ProfileStep: Int, CaseIterable {
        case about
        case goal
        case plan
        case review

        var title: LocalizedStringKey {
            switch self {
            case .about: "About you"
            case .goal: "Your direction"
            case .plan: "Your plan"
            case .review: "Your starting plan"
            }
        }

        var subtitle: LocalizedStringKey {
            switch self {
            case .about: "A few details help us calculate a useful starting point."
            case .goal: "Choose what you want your weight to do."
            case .plan: "Set a pace that feels realistic for you."
            case .review: "Review the calculated daily goals before you continue."
            }
        }
    }

    var body: some View {
        ZStack {
            AppColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                progressHeader

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                        Text(step.title)
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .foregroundStyle(AppColors.textPrimary)

                        Text(step.subtitle)
                            .font(.body)
                            .foregroundStyle(AppColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        stepContent

                        if case .error(let error) = viewModel.state,
                           viewModel.fieldErrors.isEmpty {
                            ErrorView(error: error, onRetry: nil)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 24)
                    .dismissKeyboardOnTap(focus: $focusedField)
                }
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 50)
                        .onEnded { value in
                            guard focusedField == nil else { return }
                            let horizontal = value.translation.width
                            let vertical = value.translation.height
                            guard abs(horizontal) > abs(vertical) * 1.5 else { return }

                            if horizontal < 0 {
                                advanceBySwipe()
                            } else {
                                goBack()
                            }
                        }
                )

                actionBar
            }
        }
        .tint(AppColors.accent)
        .onDisappear { focusedField = nil }
        .onAppear { viewModel.trackScreen("profile_personalization") }
        .onChange(of: viewModel.weight) { _, _ in viewModel.validateLiveValue(.weight) }
        .onChange(of: viewModel.height) { _, _ in viewModel.validateLiveValue(.height) }
        .onChange(of: viewModel.age) { _, _ in viewModel.validateLiveValue(.age) }
        .onChange(of: viewModel.gender) { _, _ in viewModel.clearFieldError("gender") }
        .onChange(of: viewModel.goal) { _, _ in
            viewModel.clearFieldError("goal")
            viewModel.validateLiveValue(.targetWeight)
            viewModel.validateLiveValue(.maintainRange)
        }
        .onChange(of: viewModel.activityLevel) { _, _ in viewModel.clearFieldError("activityLevel") }
        .onChange(of: viewModel.targetWeight) { _, _ in viewModel.validateLiveValue(.targetWeight) }
        .onChange(of: viewModel.maintainWeightMin) { _, _ in viewModel.validateLiveValue(.maintainRange) }
        .onChange(of: viewModel.maintainWeightMax) { _, _ in viewModel.validateLiveValue(.maintainRange) }
        .onChange(of: viewModel.weeklyRateKg) { _, _ in viewModel.validateLiveValue(.weeklyPace) }
        .onChange(of: viewModel.targetDate) { _, _ in viewModel.clearFieldError("targetDate") }
    }

    private var progressHeader: some View {
        VStack(spacing: 14) {
            HStack {
                Text("STEP \(step.rawValue + 1) OF \(ProfileStep.allCases.count)")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(AppColors.textSecondary)

                Spacer()

                Text("NutriFlow")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppColors.textSecondary)
            }

            HStack(spacing: 6) {
                ForEach(ProfileStep.allCases, id: \.rawValue) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? AppColors.accent : AppColors.border)
                        .frame(height: 6)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .about:
            aboutContent
        case .goal:
            goalContent
        case .plan:
            planContent
        case .review:
            reviewContent
        }
    }

    private var aboutContent: some View {
        VStack(spacing: 20) {
            ProfileInput(
                title: "Current weight",
                placeholder: "0",
                unit: UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits),
                text: $viewModel.weight,
                error: viewModel.fieldErrors["weight"],
                keyboard: .decimalPad,
                focus: $focusedField,
                focusValue: .weight
            )

            ProfileInput(
                title: "Height",
                placeholder: "0",
                unit: UnitConversion.heightUnitLabel(preferred: viewModel.preferredUnits),
                text: $viewModel.height,
                error: viewModel.fieldErrors["height"],
                keyboard: .decimalPad,
                focus: $focusedField,
                focusValue: .height
            )

            ProfileInput(
                title: "Age",
                placeholder: "0",
                unit: "years",
                text: $viewModel.age,
                error: viewModel.fieldErrors["age"],
                keyboard: .numberPad,
                focus: $focusedField,
                focusValue: .age
            )

            SelectionSection(
                title: "Gender",
                subtitle: "Used only to estimate your starting energy needs.",
                error: viewModel.fieldErrors["gender"]
            ) {
                ForEach(Gender.allCases, id: \.self) { gender in
                    ChoiceChip(
                        title: gender.displayName,
                        isSelected: viewModel.gender == gender
                    ) {
                        viewModel.gender = gender
                    }
                }
            }

            SelectionSection(
                title: "Typical daily activity",
                subtitle: "Choose the amount of movement in a usual day, outside of workouts.",
                error: viewModel.fieldErrors["activityLevel"]
            ) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    ChoiceChip(
                        title: level.displayName,
                        isSelected: viewModel.activityLevel == level
                    ) {
                        viewModel.activityLevel = level
                    }
                }
            }
        }
    }

    private var goalContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Goal.allCases, id: \.self) { goal in
                GoalChoice(
                    goal: goal,
                    isSelected: viewModel.goal == goal
                ) {
                    viewModel.goal = goal
                }
            }

            if let error = viewModel.fieldErrors["goal"] {
                ErrorMessageView(text: Text(error))
            }
        }
    }

    @ViewBuilder
    private var planContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch viewModel.goal {
            case .lose, .gain:
                ProfileInput(
                    title: "Target weight",
                    placeholder: "0",
                    unit: UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits),
                    text: $viewModel.targetWeight,
                    error: viewModel.fieldErrors["targetWeightKg"],
                    keyboard: .decimalPad,
                    focus: $focusedField,
                    focusValue: .targetWeight
                )

                inputHint(targetWeightHint)

                rateSection

                targetDateSection

                planHint("You can leave the date empty and adjust the plan later.")

            case .maintain:
                Text("Comfort range")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)

                HStack(alignment: .top, spacing: 12) {
                    ProfileInput(
                        title: "From",
                        placeholder: "0",
                        unit: UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits),
                        text: $viewModel.maintainWeightMin,
                        error: viewModel.fieldErrors["targetWeightMinKg"],
                        keyboard: .decimalPad,
                        focus: $focusedField,
                        focusValue: .maintainMin
                    )
                    ProfileInput(
                        title: "To",
                        placeholder: "0",
                        unit: UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits),
                        text: $viewModel.maintainWeightMax,
                        error: viewModel.fieldErrors["targetWeightMaxKg"],
                        keyboard: .decimalPad,
                        focus: $focusedField,
                        focusValue: .maintainMax
                    )
                }

                planHint("Each value must be between \(allowedWeightRangeText). Enter both values; the range must be 0.5–10 kg wide.")

            case nil:
                ContentUnavailableView(
                    "Choose a direction first",
                    systemImage: "arrow.left.circle",
                    description: Text("Go back and choose lose, maintain, or gain.")
                )
            }

            if let error = reviewViewModel.error {
                ErrorMessageView(text: Text(verbatim: error.localizedDescription))
            }
        }
    }

    private var rateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Weekly pace · Optional")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            Text("Pick a common pace or enter a custom value.")
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)

            HStack(spacing: 10) {
                ForEach(["0.25", "0.5", "0.75"], id: \.self) { rate in
                    ChoiceChip(
                        title: "\(paceDisplayText(rate)) \(UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits, locale: locale))",
                        isSelected: viewModel.currentWeeklyRateKg() == Double(rate)
                    ) {
                        viewModel.weeklyRateKg = paceDisplayText(rate)
                    }
                }
            }

            ProfileInput(
                title: "Custom pace · Optional",
                placeholder: "0.5",
                unit: AppLocalization.string("\(UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits, locale: locale)) / week", locale: locale),
                text: $viewModel.weeklyRateKg,
                error: viewModel.fieldErrors["weeklyRateKg"],
                keyboard: .decimalPad,
                focus: $focusedField,
                focusValue: .weeklyRate
            )

        }
    }

    private var targetDateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Set a target date · Optional", isOn: targetDateEnabled)
                .font(.headline)
                .tint(AppColors.accent)

            if !viewModel.targetDate.isEmpty {
                DatePicker(
                    "Target date",
                    selection: selectedTargetDate,
                    in: earliestTargetDate...,
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .tint(AppColors.accent)
                .padding(.vertical, 4)

                Text("Choose a date at least two weeks from today.")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
            }

            if let error = viewModel.fieldErrors["targetDate"] {
                ErrorMessageView(text: Text(error))
            }
        }
    }

    private var targetDateEnabled: Binding<Bool> {
        Binding(
            get: { !viewModel.targetDate.isEmpty },
            set: { isEnabled in
                viewModel.targetDate = isEnabled
                    ? AppDate.dateOnlyFormatter().string(from: earliestTargetDate)
                    : ""
            }
        )
    }

    private var selectedTargetDate: Binding<Date> {
        Binding(
            get: {
                AppDate.dateOnlyFormatter().date(from: viewModel.targetDate)
                    ?? earliestTargetDate
            },
            set: { date in
                viewModel.targetDate = AppDate.dateOnlyFormatter().string(from: date)
            }
        )
    }

    private var earliestTargetDate: Date {
        let today = Calendar.current.startOfDay(for: .now)
        return Calendar.current.date(byAdding: .day, value: 14, to: today) ?? today
    }

    private func planHint(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.subheadline)
            .foregroundStyle(AppColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func inputHint(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(AppColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var allowedWeightRangeText: String {
        let minimum = UnitConversion.formatBodyWeight(kg: 20, preferred: viewModel.preferredUnits)
        let maximum = UnitConversion.formatBodyWeight(kg: 400, preferred: viewModel.preferredUnits)
        let unit = UnitConversion.bodyWeightUnitLabel(preferred: viewModel.preferredUnits)
        return "\(minimum)–\(maximum) \(unit)"
    }

    private var targetWeightHint: String {
        let direction = AppLocalization.serverText(
            viewModel.goal == .gain ? "higher" : "lower",
            locale: locale
        )
        return AppLocalization.string(
            "Enter a value between \(allowedWeightRangeText). It must be \(direction) than your current weight.",
            locale: locale
        )
    }

    @ViewBuilder
    private var reviewContent: some View {
        if reviewViewModel.isLoading {
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("Calculating a safe starting plan…")
                    .foregroundStyle(AppColors.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 260)
        } else if let preview = reviewViewModel.preview {
            let metrics = preview.applied ?? preview.suggested ?? preview.recommended
            VStack(alignment: .leading, spacing: 16) {
                if let calories = metrics?.dailyCaloriesGoal {
                    PlanMetricRow(title: "Daily calories", value: "\(Int(calories.rounded())) kcal")
                }
                if let rate = preview.calories?.targetRateKgPerWeek
                    ?? preview.basis?.weeklyRateKg {
                    PlanMetricRow(title: "Weekly pace", value: weeklyPaceText(rate))
                }
                HStack(spacing: 12) {
                    PlanMetricRow(title: "Protein", value: grams(metrics?.dailyProteinGoal))
                    PlanMetricRow(title: "Fat", value: grams(metrics?.dailyFatGoal))
                    PlanMetricRow(title: "Carbs", value: grams(metrics?.dailyCarbsGoal))
                }

                if let completion = preview.estimatedCompletion {
                    completionSummary(preview: preview, completion: completion)
                }

                Button("Adjust plan") {
                    step = .plan
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.accent)
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(AppColors.warning)
                Text("We couldn’t load your starting plan.")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)
                if let error = reviewViewModel.error {
                    Text(verbatim: error.localizedDescription)
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                Button("Try again") {
                    if let previewDraft {
                        reviewViewModel.retry(draft: previewDraft)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 260)
        }
    }

    private func grams(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(value.formatted(.number.precision(.fractionLength(1)).locale(locale))) \(UnitConversion.localizedUnitLabel("g", locale: locale))"
    }

    /// Canonical kg chip value -> text in the preferred unit for the field.
    private func paceDisplayText(_ kgText: String) -> String {
        UnitConversion.bodyWeightToDisplay(
            kg: Double(kgText) ?? 0,
            preferred: viewModel.preferredUnits
        ).formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private func weeklyPaceText(_ rate: Double) -> String {
        let absolute = abs(rate)
        guard absolute > 0 else { return AppLocalization.string( "Maintain weight", locale: locale) }
        return UnitConversion.formatWeeklyRate(
            kgPerWeek: absolute,
            preferred: viewModel.preferredUnits,
            locale: locale
        )
    }

    private func formattedDate(_ value: String?) -> String? {
        guard let value else { return nil }
        let date = AppDate.dateOnlyFormatter().date(from: value)
            ?? AppDate.parseISO(value)
        guard let date else { return value }
        return AppDate.displayFormatter("d MMMM yyyy", locale: locale).string(from: date)
    }

    private func completionSummary(
        preview: GoalsPreview,
        completion: GoalEstimatedCompletion
    ) -> some View {
        let targetDate = formattedDate(preview.basis?.targetDate)
        let estimatedDate = formattedDate(
            completion.plannedDate ?? completion.byTrendDate
        )

        return VStack(alignment: .leading, spacing: 12) {
            Text("Your timeline")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            if let targetDate {
                timelineRow(
                    title: "Your target date",
                    value: targetDate,
                    systemImage: "calendar"
                )
            }

            timelineRow(
                title: "Estimated at this pace",
                value: estimatedDate ?? "Calculated from your pace",
                systemImage: "chart.line.uptrend.xyaxis"
            )

            Label(
                completionExplanation(preview: preview, completion: completion),
                systemImage: "info.circle.fill"
            )
            .font(.footnote)
            .foregroundStyle(AppColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            AppColors.surfaceSecondary,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppColors.textTertiary.opacity(0.5), lineWidth: 1)
        }
    }

    private func timelineRow(
        title: LocalizedStringKey,
        value: String,
        systemImage: String
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(AppColors.accent)
                .frame(width: 18)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func completionExplanation(
        preview: GoalsPreview,
        completion: GoalEstimatedCompletion
    ) -> String {
        let warnings = Set(preview.calories?.warnings ?? [])
        let pace = preview.calories?.targetRateKgPerWeek
            ?? completion.targetRateKgPerWeek
            ?? preview.basis?.weeklyRateKg

        if preview.basis?.weeklyRateKg != nil && completion.plannedDate != nil {
            return AppLocalization.string("You chose a target date, but the selected weekly pace takes priority, so the estimate follows the pace.", locale: locale)
        }

        if warnings.contains("target_rate_limited_to_safe_maximum")
            || warnings.contains("derived_rate_limited_to_safe_maximum") {
            return AppLocalization.string("Your date would require a faster pace than we consider safe, so the plan uses a safer pace of \(pace.map(weeklyPaceText) ?? AppLocalization.serverText("the recommended rate", locale: locale)).", locale: locale)
        }

        if warnings.contains("target_rate_increased_to_safe_minimum")
            || warnings.contains("derived_rate_increased_to_safe_minimum") {
            return AppLocalization.string("Your date would require a slower pace than our safe minimum, so the plan uses \(pace.map(weeklyPaceText) ?? AppLocalization.serverText("the recommended rate", locale: locale)) instead.", locale: locale)
        }

        switch preview.calories?.paceSource {
        case "explicit_rate":
            return AppLocalization.string("Your selected weekly pace takes priority over the target date, so the estimate follows that pace.", locale: locale)
        case "target_date":
            return AppLocalization.string("We calculated the weekly pace needed to work toward your target date. This is still an estimate.", locale: locale)
        case "recommended_default":
            return AppLocalization.string("No weekly pace was selected, so this estimate uses a safe recommended pace.", locale: locale)
        default:
            return AppLocalization.string("This is an estimate based on your current weight, target, and selected pace.", locale: locale)
        }
    }

    private var actionBar: some View {
        VStack(spacing: 12) {
            if step != .about {
                Button("Back") {
                    goBack()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.textSecondary)
            }

            Button(action: advance) {
                HStack(spacing: 10) {
                    if isTransitioning || viewModel.state.isSaving ||
                        (step == .plan || step == .review) && reviewViewModel.isLoading {
                        ProgressView()
                            .tint(AppColors.accentOnPrimary)
                    }
                    Text(primaryActionTitle)
                    Image(systemName: step == .plan ? "checkmark" : "arrow.right")
                }
                .font(.headline)
                .foregroundStyle(AppColors.accentOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 56)
                .background(AppColors.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(
                isTransitioning ||
                viewModel.state.isSaving ||
                (step == .plan && reviewViewModel.isLoading) ||
                (step == .review && (reviewViewModel.isLoading || reviewViewModel.preview == nil))
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(AppColors.background)
    }

    private var primaryActionTitle: LocalizedStringKey {
        switch step {
        case .plan: "Create my plan"
        case .review: "Continue with this plan"
        case .about, .goal: "Continue"
        }
    }

    private func advance() {
        focusedField = nil
        guard !isTransitioning else { return }

        switch step {
        case .about:
            viewModel.fieldErrors.removeAll()
            guard viewModel.validateProfileIdentity() else { return }
            step = .goal

        case .goal:
            viewModel.fieldErrors.removeAll()
            guard viewModel.validateGoalSelection() else { return }
            step = .plan

        case .plan:
            guard viewModel.validatePlanDraft(),
                  let draft = viewModel.makePreviewDraft() else {
                moveToFirstInvalidStep()
                return
            }
            previewDraft = draft
            isTransitioning = true
            Task {
                defer { isTransitioning = false }
                await reviewViewModel.load(draft: draft)
                guard reviewViewModel.preview != nil else { return }
                step = .review
            }

        case .review:
            guard !isTransitioning else { return }
            isTransitioning = true
            Task {
                defer { isTransitioning = false }
                guard await viewModel.createProfile() else {
                    moveToFirstInvalidStep()
                    return
                }
                viewModel.completeInitialPlanReview()
            }
        }
    }

    private func advanceBySwipe() {
        guard step != .review else { return }
        advance()
    }

    private func goBack() {
        focusedField = nil
        guard step != .about, !isTransitioning else { return }
        step = ProfileStep(rawValue: step.rawValue - 1) ?? .about
    }

    private func moveToFirstInvalidStep() {
        let errors = viewModel.fieldErrors
        if ["weight", "height", "age", "gender", "activityLevel"].contains(where: { errors[$0] != nil }) {
            step = .about
        } else if errors["goal"] != nil {
            step = .goal
        } else {
            step = .plan
        }
    }
}

private struct PlanMetricRow: View {
    let title: LocalizedStringResource
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(AppColors.textPrimary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppColors.border, lineWidth: 1)
        }
    }
}

private struct ProfileInput: View {
    let title: LocalizedStringResource
    let placeholder: String
    let unit: String
    @Binding var text: String
    let error: LocalizedStringResource?
    let keyboard: UIKeyboardType
    var focus: FocusState<ProfileField?>.Binding? = nil
    var focusValue: ProfileField? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            HStack(spacing: 10) {
                if let focus, let focusValue {
                    TextField(placeholder, text: $text)
                        .focused(focus, equals: focusValue)
                        .keyboardType(keyboard)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                }

                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(error == nil ? AppColors.border : AppColors.error, lineWidth: 1)
            }

            if let error {
                ErrorMessageView(text: Text(error))
            }
        }
    }
}

private struct SelectionSection<Content: View>: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let error: LocalizedStringResource?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10, content: content)
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    alignment: .leading,
                    spacing: 10
                ) {
                    content()
                }
            }

            if let error {
                ErrorMessageView(text: Text(error))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surfaceSecondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ChoiceChip: View {
    let title: LocalizedStringResource
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        SelectableChip(title: title, isSelected: isSelected, action: action)
    }
}

struct SelectableChip: View {
    let title: LocalizedStringResource
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(isSelected ? AppColors.accentOnPrimary : AppColors.textPrimary)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(
                Capsule()
                    .fill(isSelected ? AppColors.accent : AppColors.surface)
                    .stroke(
                        isSelected ? AppColors.accent : AppColors.textTertiary.opacity(0.7),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct GoalChoice: View {
    let goal: Goal
    let isSelected: Bool
    let action: () -> Void

    private var detail: LocalizedStringKey {
        switch goal {
        case .lose: "Set a lower target weight and a sustainable pace."
        case .maintain: "Stay within a weight range that feels right."
        case .gain: "Set a higher target weight and build gradually."
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? AppColors.accent : AppColors.textSecondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text(goal.displayName)
                        .font(.headline)
                        .foregroundStyle(AppColors.textPrimary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? AppColors.accent.opacity(0.14) : AppColors.surface,
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        isSelected ? AppColors.accent : AppColors.textTertiary.opacity(0.5),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
        }
        .buttonStyle(.plain)
    }
}

#Preview("Onboarding · Light") {
    let container = AppDependencyContainer()
    let coordinator = AppCoordinator(container: container)
    let viewModel = ProfileViewModel(
        coordinator: coordinator,
        authService: MockAuthService(),
        profileService: MockProfileService(),
        userService: MockUserService()
    )

    let reviewViewModel = InitialPlanReviewViewModel(
        coordinator: coordinator,
        service: MockGoalsService()
    )

    ProfileOnboardingView(
        viewModel: viewModel,
        reviewViewModel: reviewViewModel
    )
    .preferredColorScheme(.light)
}

#Preview("Onboarding · Dark") {
    let container = AppDependencyContainer()
    let coordinator = AppCoordinator(container: container)
    let viewModel = ProfileViewModel(
        coordinator: coordinator,
        authService: MockAuthService(),
        profileService: MockProfileService(),
        userService: MockUserService()
    )

    let reviewViewModel = InitialPlanReviewViewModel(
        coordinator: coordinator,
        service: MockGoalsService()
    )

    ProfileOnboardingView(
        viewModel: viewModel,
        reviewViewModel: reviewViewModel
    )
    .preferredColorScheme(.dark)
}
