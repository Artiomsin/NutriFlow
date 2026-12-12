import SwiftUI
import Charts
import UIKit

@MainActor
struct SleepHistoryView: View {

    @Bindable var vm: SleepViewModel

    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView(showsIndicators: false) {
            switch vm.state {
            case .idle:
                idleOrError
            case .loading:
                idleOrError
            case .needsAccess:
                Text("Connect Apple Health to see sleep history")
                    .foregroundColor(AppColors.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 300)
            case .denied:
                VStack(spacing: 12) {
                    Text("No sleep data is available. Check access in the Health app:\n\(HealthKitAccess.permissionPath)")
                        .font(.footnote)
                        .foregroundColor(AppColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 300)
            case .unavailable:
                Text("Health data unavailable on this device")
                    .font(.footnote)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 300)
            case .error(let error):
                ErrorView(
                    error: error,
                    onRetry: { Task { await vm.refreshHistory() } }
                )
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                .frame(maxWidth: .infinity, minHeight: 300)
            case .loaded, .empty:
                if vm.isHistoryLoading && vm.history.isEmpty {
                    SleepHistorySkeleton()
                } else if vm.history.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "moon")
                            .font(.title2)
                            .foregroundColor(AppColors.textSecondary)
                        Text("No sleep data")
                            .font(.headline)
                            .foregroundColor(AppColors.textPrimary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    historyContent(vm.history)
                }
            }
        }
        .refreshable {
            let task = Task { await vm.refreshHistory() }
            await task.value
        }
        .background(AppColors.background)
        .navigationTitle("Sleep")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            vm.trackScreenView()
            await vm.loadHistoryIfNeeded()
        }
        .navigationDestination(item: $vm.selectedNight) { night in
            NightDetailView(vm: vm, night: night)
                .task { await vm.loadNightDetail(night) }
        }
    }

    /// .idle and .loading both used to render a bare ProgressView, so a failed
    /// first history load left the screen spinning forever with the error
    /// invisible. The error has to win over the spinner here.
    @ViewBuilder
    private var idleOrError: some View {
        if let historyError = vm.historyError, !vm.isHistoryLoading {
            ErrorView(
                error: historyError,
                onRetry: { Task { await vm.refreshHistory() } }
            )
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .frame(maxWidth: .infinity, minHeight: 300)
        } else {
            SleepHistorySkeleton()
        }
    }

    private func historyContent(_ nights: [HealthKitSleep]) -> some View {
        VStack(spacing: 16) {
            if let historyError = vm.historyError {
                ErrorView(
                    error: historyError,
                    onRetry: { Task { await vm.refreshHistory() } }
                )
            }
            trendChart(nights)
            VStack(alignment: .leading, spacing: 10) {
                Text("Nights")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textSecondary)
                VStack(spacing: 8) {
                    ForEach(nights) { night in
                        Button { vm.selectedNight = night } label: {
                            nightRow(night)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, AppSpacing.paddingHorizontal)
        .padding(.vertical)
    }

    private func trendChart(_ nights: [HealthKitSleep]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Last 7 nights", systemImage: "chart.bar.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textSecondary)
            Chart(nights.sorted { $0.startDate < $1.startDate }) { night in
                BarMark(
                    x: .value("Date", night.startDate, unit: .day),
                    y: .value("Hours", night.asleepSeconds / 3600)
                )
                .foregroundStyle(AppColors.accent.opacity(0.8))
                .cornerRadius(4)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day)) }
            .frame(height: 140)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardSurface()
    }

    private func nightRow(_ night: HealthKitSleep) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppDate.displayFormatter("EEE, MMM d", locale: locale).string(from: night.startDate))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)
                if let efficiency = night.efficiency {
                    Text(
                        "\((efficiency / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))) efficiency"
                    )
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
            Spacer()
            HStack(spacing: 8) {
                if let hr = night.heartRateAvg {
                    Label(AppLocalization.string( "\(Int(hr.rounded())) bpm", locale: locale), systemImage: "heart.fill")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
                Text("\(formattedHours(night.asleepSeconds)) \(UnitConversion.localizedUnitLabel("h", locale: locale))")
                    .font(.headline)
                    .foregroundColor(AppColors.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            }
        }
        .padding()
        .appCardSurface()
    }

    private func formattedHours(_ seconds: Double) -> String {
        (seconds / 3600).formatted(
            .number
                .precision(.fractionLength(1))
                .locale(locale)
        )
    }
}

private struct NightDetailView: View {
    @Bindable var vm: SleepViewModel
    let night: HealthKitSleep

    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                metricsCard
                if let detailError = vm.detailError {
                    ErrorView(
                        error: detailError,
                        onRetry: { Task { await vm.loadNightDetail(night) } }
                    )
                }
                if !vm.timeline.isEmpty {
                    timelineChart
                }
                heartRateChart
                stageProportions
                comparisonChart
            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.vertical)
        }
        .background(AppColors.background)
        .navigationTitle(AppDate.displayFormatter("EEE, MMM d", locale: locale).string(from: night.startDate))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { vm.clearSelection() }
    }

    private var metricsCard: some View {
        HStack(spacing: 12) {
            metric("bed.double.fill", "\(formattedHours(night.asleepSeconds)) \(UnitConversion.localizedUnitLabel("h", locale: locale))", "Asleep")
            metric("moon", "\(formattedHours(night.timeInBedSeconds)) \(UnitConversion.localizedUnitLabel("h", locale: locale))", "In bed")
            metric(
                "heart.fill",
                night.heartRateAvg.map {
                    $0.formatted(.number.precision(.fractionLength(0)).locale(locale))
                } ?? "–",
                "bpm"
            )
            metric(
                "gauge.with.dots.needle.50percent",
                night.efficiency.map {
                    ($0 / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
                } ?? "–",
                "efficiency"
            )
        }
        .padding()
        .appCardSurface()
    }

    private func formattedHours(_ seconds: Double) -> String {
        (seconds / 3600).formatted(
            .number
                .precision(.fractionLength(1))
                .locale(locale)
        )
    }

    private var timelineChart: some View {
        chartCard("Sleep stages", "chart.bar.xaxis") {
            Chart(Array(vm.timeline.enumerated()), id: \.element.id) { index, segment in
                BarMark(
                    xStart: .value("Start", segment.startDate),
                    xEnd: .value("End", segment.endDate),
                    y: .value("Row", index)
                )
                .foregroundStyle(color(for: segment.stage))
            }
            .chartYScale(domain: [-1, vm.timeline.count])
            .frame(height: max(80, CGFloat(vm.timeline.count) * 14))
        }
    }

    private var heartRateChart: some View {
        chartCard(
            "Heart rate during sleep",
            "heart.fill"
        ) {
            if vm.sleepHeartRatePoints.isEmpty {

                ContentUnavailableView(
                    "No heart rate data",
                    systemImage: "heart.slash"
                )
                .frame(height: 180)

            } else {

                Chart(vm.sleepHeartRatePoints) { point in

                    LineMark(
                        x: .value(
                            "Time",
                            point.date
                        ),
                        y: .value(
                            "BPM",
                            point.bpm
                        )
                    )
                }
                .chartXAxis {
                    AxisMarks(
                        values: .stride(by: .hour)
                    ) {
                        AxisGridLine()

                        AxisValueLabel(
                            format: .dateTime.hour()
                        )
                    }
                }
                .frame(height: 180)
            }
        }
    }
    
    private var stageProportions: some View {
        let items = [
            (SleepStage.core, night.coreSeconds),
            (SleepStage.deep, night.deepSeconds),
            (SleepStage.rem, night.remSeconds),
            (SleepStage.unspecified, night.unspecifiedSeconds),
            (SleepStage.awake, night.awakeSeconds)
        ].filter { $0.1 > 0 }

        return chartCard("Stage proportions", "chart.pie.fill") {
            Chart(items, id: \.0) { stage, seconds in
                SectorMark(
                    angle: .value("Seconds", seconds),
                    innerRadius: .ratio(0.62),
                    angularInset: 2
                )
                .foregroundStyle(color(for: stage))
                .cornerRadius(4)
            }
            .frame(height: 180)
        }
    }

    @ViewBuilder
    private var comparisonChart: some View {
        if let bars = comparisonBars() {
            chartCard("This night vs average", "chart.bar.doc.horizontal", showStagesLegend: false) {
                Chart(bars) { bar in
                    BarMark(
                        x: .value("Metric", bar.label),
                        y: .value("Hours", bar.hours)
                    )
                    .foregroundStyle(seriesColor(for: bar.series))
                    .position(by: .value("Series", bar.series))
                }
                .frame(height: 160)
                HStack(spacing: 8) {
                    legendItem("This night", AppColors.accent)
                    legendItem("avg (\(avgNightCount))", AppColors.textSecondary.opacity(0.6))
                }
            }
        } else {
            chartCard("This night vs average", "chart.bar.doc.horizontal", showStagesLegend: false) {
                Text("Need at least 2 other nights to compare")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            }
        }
    }

    private var avgNightCount: Int {
        max(0, vm.history.filter { $0.id != night.id }.count)
    }

    private func seriesColor(for series: String) -> Color {
        series == "This night" ? AppColors.accent : AppColors.textSecondary.opacity(0.6)
    }

    private func comparisonBars() -> [ComparisonBar]? {
        let others = vm.history.filter { $0.id != night.id }
        guard others.count >= 2 else { return nil }

        let avgSeries = "avg (\(others.count))"
        let avg: [String: Double] = ["asleep", "deep", "rem", "awake"].reduce(into: [:]) { dict, key in
            dict[key] = others.reduce(0.0) { $0 + Self.seconds(for: key, in: $1) } / Double(others.count)
        }

        let asleepLabel = AppLocalization.string( "Asleep", locale: locale)
        let deepLabel = AppLocalization.string( "Deep", locale: locale)
        let remLabel = AppLocalization.string( "REM", locale: locale)
        let awakeLabel = AppLocalization.string( "Awake", locale: locale)

        return [
            ComparisonBar(label: asleepLabel, series: "This night", hours: night.asleepSeconds / 3600),
            ComparisonBar(label: asleepLabel, series: avgSeries, hours: (avg["asleep"] ?? 0) / 3600),
            ComparisonBar(label: deepLabel, series: "This night", hours: night.deepSeconds / 3600),
            ComparisonBar(label: deepLabel, series: avgSeries, hours: (avg["deep"] ?? 0) / 3600),
            ComparisonBar(label: remLabel, series: "This night", hours: night.remSeconds / 3600),
            ComparisonBar(label: remLabel, series: avgSeries, hours: (avg["rem"] ?? 0) / 3600),
            ComparisonBar(label: awakeLabel, series: "This night", hours: night.awakeSeconds / 3600),
            ComparisonBar(label: awakeLabel, series: avgSeries, hours: (avg["awake"] ?? 0) / 3600)
        ]
    }

    private static func seconds(for key: String, in sleep: HealthKitSleep) -> Double {
        switch key {
        case "asleep": return sleep.asleepSeconds
        case "deep": return sleep.deepSeconds
        case "rem": return sleep.remSeconds
        case "awake": return sleep.awakeSeconds
        default: return 0
        }
    }

    private func chartCard(
        _ title: LocalizedStringKey,
        _ icon: String,
        showStagesLegend: Bool = true,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textSecondary)
            content()
            if showStagesLegend {
                HStack(spacing: 8) {
                    legendItem("Core", color(for: .core))
                    legendItem("Deep", color(for: .deep))
                    legendItem("REM", color(for: .rem))
                    legendItem("Awake", color(for: .awake))
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardSurface()
    }

    private func legendItem(_ text: LocalizedStringKey, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.caption2)
                .foregroundColor(AppColors.textSecondary)
        }
    }
}

private func metric(_ icon: String, _ value: String, _ unit: LocalizedStringKey) -> some View {
    VStack(spacing: 6) {
        Image(systemName: icon).foregroundColor(AppColors.accent)
        Text(value).font(.subheadline.bold()).foregroundColor(AppColors.textPrimary)
        Text(unit).font(.caption2).foregroundColor(AppColors.textSecondary)
    }
    .frame(maxWidth: .infinity)
}

private func color(for stage: SleepStage) -> Color {
    switch stage {
    case .inBed: return AppColors.textSecondary.opacity(0.4)
    case .awake: return .orange.opacity(0.7)
    case .core: return AppColors.accent.opacity(0.45)
    case .deep: return AppColors.accent.opacity(0.8)
    case .rem: return AppColors.accent
    case .unspecified: return AppColors.textSecondary.opacity(0.5)
    }
}

struct ComparisonBar: Identifiable {
    let label: String
    let series: String
    let hours: Double
    var id: String { label + series }
}


#Preview {
    let vm = SleepViewModel(
        coordinator: SleepSyncCoordinator(
            healthKitService: MockSleepHealthKit(),
            sleepService: MockSleepService(),
            cacheService: CacheService()
        )
    )
    Task { @MainActor in await vm.loadHistoryIfNeeded() }
    return NavigationStack {
        SleepHistoryView(vm: vm)
    }
    .preferredColorScheme(.dark)
}
