//
//  SleepCard.swift
//  Nutriflow
//

import SwiftUI

@MainActor
struct SleepCard: View {

    @Environment(\.locale) private var locale

    @Bindable var vm: SleepViewModel
    var onTap: () -> Void = {}
    var goals: UserGoals? = nil

    var body: some View {
        switch vm.lastNightState {
        case .idle, .loading:
            sleepSkeleton
        case .needsAccess:
            accessPrompt
        case .denied:
            deniedPrompt
        case .unavailable:
            unavailablePrompt
        case .empty:
            emptyPrompt
        case .error(let error):
            ErrorView(
                error: error,
                onRetry: { Task { await vm.reloadLastNight() } }
            )
            .padding(.horizontal, AppSpacing.paddingHorizontal)
        case .loaded(let night):
            Button(action: onTap) {
                sleepContent(night)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens sleep history")
        }
    }

    private var accessPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.largeTitle)
                .foregroundColor(AppColors.accent)
            Text("Track your sleep")
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)
            Text("Connect Apple Health to see your sleep stages and quality.")
                .font(.footnote)
                .foregroundColor(AppColors.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await vm.connectTapped() }
            } label: {
                Text("Connect Health")
                    .font(.headline)
                    .foregroundColor(AppColors.accentOnPrimary)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(AppColors.accent)
                    .cornerRadius(AppRadius.medium)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .appCardSurface()
    }

    private var deniedPrompt: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz")
                    .foregroundColor(AppColors.textSecondary)
                Text("No sleep data is available")
                    .font(.footnote)
                    .foregroundColor(AppColors.textSecondary)
            }
            Text("Check access in the Health app:\n\(HealthKitAccess.permissionPath)")
                .font(.caption2)
                .foregroundColor(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .appCardSurface()
    }

    private var unavailablePrompt: some View {
        HStack {
            Image(systemName: "moon.zzz")
                .foregroundColor(AppColors.textSecondary)
            Text("Health data unavailable on this device")
                .font(.footnote)
                .foregroundColor(AppColors.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
        .appCardSurface()
    }

    private var emptyPrompt: some View {
        HStack(spacing: 10) {
            Image(systemName: "moon.zzz")
                .font(.title3)
                .foregroundColor(AppColors.textSecondary)
            Text("No sleep data")
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .appCardSurface()
    }

    private func sleepContent(_ sleep: HealthKitSleep) -> some View {
        VStack(spacing: 12) {
            HStack {
                Label {
                    if vm.showsOlderNight {
                        Text("Last recorded night")
                    } else {
                        Text("Sleep")
                    }
                } icon: {
                    Image(systemName: "moon.zzz.fill")
                }
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)
                Spacer()
                if let hr = sleep.heartRateAvg {
                    Label(AppLocalization.string( "\(Int(hr.rounded())) bpm", locale: locale), systemImage: "heart.fill")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }

            if vm.showsOlderNight {
                Text(sleep.startDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)))
                    .font(.caption2)
                    .foregroundColor(AppColors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 16) {
                SleepMetric(
                    icon: "bed.double.fill",
                    value: hours(sleep.asleepSeconds),
                    unit: "Asleep"
                )
                SleepMetric(
                    icon: "moon",
                    value: hours(sleep.timeInBedSeconds),
                    unit: "In bed"
                )
                if sleep.awakeSeconds > 0 {
                    SleepMetric(
                        icon: "alarm",
                        value: hours(sleep.awakeSeconds),
                        unit: "Awake"
                    )
                }
            }

            StageBar(
                core: sleep.coreSeconds,
                deep: sleep.deepSeconds,
                rem: sleep.remSeconds,
                unspecified: sleep.unspecifiedSeconds
            )

            let stats = statistics(sleep)
            if !stats.isEmpty {
                Text(stats)
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
                    
            }

            if let minMinutes = goals?.nightlySleepMinMinutes,
               let maxMinutes = goals?.nightlySleepMaxMinutes,
               maxMinutes > 0 {
                ActivityGoalRow(
                    icon: "moon.zzz.fill",
                    label: "Sleep goal",
                    current: Int(sleep.asleepSeconds / 60),
                    goal: maxMinutes,
                    color: .indigo,
                    displayCurrent: hours(sleep.asleepSeconds),
                    displayGoal: sleepGoalRangeText(min: minMinutes, max: maxMinutes),
                    
                )
            }

            HStack(spacing: 8) {
                Label("Sleep history", systemImage: "clock.arrow.circlepath")
                Image(systemName: "arrow.right")
            }
            .font(.subheadline)
            .bold()
            .foregroundStyle(AppColors.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(AppColors.accent.opacity(0.12), in: Capsule())
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardSurface(level: .prominent)
    }

    private func hours(_ seconds: Double) -> String {
        "\(formattedHours(seconds)) \(UnitConversion.localizedUnitLabel("h", locale: locale))"
    }

    private func sleepGoalRangeText(min: Int, max: Int) -> String {
        "\(formattedHours(Double(min) * 60, fractionDigits: 0))–\(formattedHours(Double(max) * 60, fractionDigits: 0)) \(UnitConversion.localizedUnitLabel("h", locale: locale))"
    }

    private func formattedHours(_ seconds: Double, fractionDigits: Int = 1) -> String {
        (seconds / 3600).formatted(
            .number
                .precision(.fractionLength(fractionDigits))
                .locale(locale)
        )
    }

    private func statistics(_ sleep: HealthKitSleep) -> String {
        var parts: [String] = []
        if sleep.awakenings > 0 { parts.append(AppLocalization.string( "\(sleep.awakenings) awakenings", locale: locale)) }
        if let efficiency = sleep.efficiency {
            let percentage = (efficiency / 100).formatted(
                .percent.precision(.fractionLength(0)).locale(locale)
            )
            parts.append(AppLocalization.string( "\(percentage) efficiency", locale: locale))
        }
        if sleep.segmentCount > 0 { parts.append(AppLocalization.string( "\(sleep.segmentCount) segments", locale: locale)) }
        return parts.joined(separator: " · ")
    }
    
    private var sleepSkeleton: some View {
        VStack(spacing: 12) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    skeletonPlaceholder(width: 18, height: 18)
                        .clipShape(Circle())

                    skeletonPlaceholder(width: 55, height: 17)
                }

                Spacer()

                HStack(spacing: 5) {
                    skeletonPlaceholder(width: 12, height: 12)
                        .clipShape(Circle())

                    skeletonPlaceholder(width: 48, height: 12)
                }
            }

            // Metrics
            HStack(spacing: 16) {
                sleepMetricSkeleton
                sleepMetricSkeleton
                sleepMetricSkeleton
            }

            // Sleep stages
            // Sleep stages
            VStack(spacing: 10) {
                HStack(spacing: 2) {
                    stageBarSkeleton
                    stageBarSkeleton
                    stageBarSkeleton
                }
                .frame(maxWidth: .infinity)
                .frame(height: 8)

                HStack(spacing: 8) {
                    stageLegendSkeleton
                    stageLegendSkeleton
                    stageLegendSkeleton
                    stageLegendSkeleton
                }
            }

            // Statistics
            skeletonPlaceholder(width: 180, height: 12)

            // Sleep goal
            if let _ = goals?.nightlySleepMinMinutes,
               let maxMinutes = goals?.nightlySleepMaxMinutes,
               maxMinutes > 0 {
                VStack(spacing: 10) {
                    HStack {
                        skeletonPlaceholder(width: 90, height: 13)

                        Spacer()

                        skeletonPlaceholder(width: 75, height: 13)
                    }

                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppColors.textSecondary.opacity(0.12))
                        .frame(maxWidth: .infinity)
                        .frame(height: 8)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardSurface(level: .prominent)
        .accessibilityLabel("Loading sleep data")
    }

    private var sleepMetricSkeleton: some View {
        VStack(spacing: 6) {
            skeletonPlaceholder(width: 18, height: 18)
                .clipShape(Circle())

            skeletonPlaceholder(width: 48, height: 18)

            skeletonPlaceholder(width: 45, height: 12)
        }
        .frame(maxWidth: .infinity)
    }

    private var stageBarSkeleton: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(AppColors.textSecondary.opacity(0.12))
            .frame(maxWidth: .infinity)
            .frame(height: 8)
    }

    private var stageLegendSkeleton: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(AppColors.textSecondary.opacity(0.12))
                .frame(width: 6, height: 6)

            skeletonPlaceholder(width: 27, height: 10)
        }
    }

    private func skeletonPlaceholder(
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(AppColors.textSecondary.opacity(0.12))
            .frame(width: width, height: height)
    }
}

private struct SleepMetric: View {
    let icon: String
    let value: String
    let unit: LocalizedStringKey

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(AppColors.accent)
            Text(value)
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)
            Text(unit)
                .font(.caption)
                .foregroundColor(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct StageBar: View {
    let core: Double
    let deep: Double
    let rem: Double
    let unspecified: Double

    private var total: Double {
        core + deep + rem + unspecified
    }

    var body: some View {
        if total > 0 {
            VStack(spacing: 10) {
                HStack(spacing: 2) {
                    if core > 0 {
                        stage(AppColors.accent.opacity(0.45))
                    }
                    if deep > 0 {
                        stage(AppColors.accent.opacity(0.75))
                    }
                    if rem > 0 {
                        stage(AppColors.accent)
                    }
                    if unspecified > 0 {
                        stage(AppColors.textSecondary.opacity(0.5))
                    }
                }
                HStack(spacing: 8) {
                    legendItem("Core", AppColors.accent.opacity(0.45))
                    legendItem("Deep", AppColors.accent.opacity(0.75))
                    legendItem("REM", AppColors.accent)
                    if unspecified > 0 {
                        legendItem("Other", AppColors.textSecondary.opacity(0.5))
                    }
                }
            }
        }
    }

    private func stage(_ color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(maxWidth: .infinity)
            .frame(height: 8)
    }

    private func legendItem(_ text: LocalizedStringKey, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.caption2)
        .foregroundColor(AppColors.textSecondary)
    }
}

#Preview("Loaded") {
    let vm = SleepViewModel(
        coordinator: SleepSyncCoordinator(
            healthKitService: MockSleepHealthKit(),
            sleepService: MockSleepService(),
            cacheService: CacheService()
        )
    )
    vm.state = .loaded([HealthKitSleep(
        id: UUID(),
        startDate: Date(),
        endDate: Date().addingTimeInterval(8 * 3600),
        timeInBedSeconds: 7.5 * 3600,
        asleepSeconds: 7 * 3600,
        awakeSeconds: 0.5 * 3600,
        coreSeconds: 4 * 3600,
        deepSeconds: 1.5 * 3600,
        remSeconds: 1.5 * 3600,
        unspecifiedSeconds: 0,
        awakenings: 1,
        segmentCount: 5,
        onsetLatencySeconds: 600,
        efficiency: 93,
        heartRateAvg: 58,
        segments: []
    )])
    return SleepCard(vm: vm)
        .padding()
        .background(AppColors.background)
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    let vm = SleepViewModel(
        coordinator: SleepSyncCoordinator(
            healthKitService: MockSleepHealthKit(),
            sleepService: MockSleepService(),
            cacheService: CacheService()
        )
    )
    vm.state = .loading

    return SleepCard(vm: vm)
        .padding()
        .background(AppColors.background)
        .preferredColorScheme(.dark)
}

#Preview("Needs Access") {
    let vm = SleepViewModel(
        coordinator: SleepSyncCoordinator(
            healthKitService: MockSleepHealthKit(),
            sleepService: MockSleepService(),
            cacheService: CacheService()
        )
    )
    vm.state = .needsAccess
    return SleepCard(vm: vm)
        .padding()
        .background(AppColors.background)
        .preferredColorScheme(.dark)
}
