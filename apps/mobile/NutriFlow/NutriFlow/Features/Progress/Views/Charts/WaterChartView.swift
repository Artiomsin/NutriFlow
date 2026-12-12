//
//  WaterChartView.swift
//  Nutriflow
//
//  Created by Artem on 20.05.26.
//

import SwiftUI
import Charts
struct WaterChartView: View {
    let data: [ChartDataPoint]
    /// Period total computed from the daily data in `ProgressChartViewModel`.
    let totalMl: Int
    let valueDescription: String
    let canTap: Bool
    let onBarTap: ((ChartDataPoint) -> Void)?
    let initialScrollX: String
    @State private var prefsStore = PreferencesStore.shared
    @Environment(\.locale) private var locale
    @State private var selectedPointLabel: String?

    init(data: [ChartDataPoint], totalMl: Int, valueDescription: String, canTap: Bool = false, onBarTap: ((ChartDataPoint) -> Void)? = nil, initialScrollX: String = "") {
        self.data = data
        self.totalMl = totalMl
        self.valueDescription = valueDescription
        self.canTap = canTap
        self.onBarTap = onBarTap
        self.initialScrollX = initialScrollX
        _selectedPointLabel = State(
            initialValue: canTap
                ? data.last(where: { $0.waterMl > 0 })?.label
                : nil
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "drop.fill").foregroundColor(.blue)
                Text("Water Intake (Total)").font(.headline).foregroundColor(AppColors.textPrimary)
                Spacer()
                Text(UnitConversion.formatAmount(grams: totalMl, unit: "ml", preferred: prefsStore.preferredUnits, locale: locale)).font(.subheadline).foregroundColor(AppColors.textSecondary)
            }
            Chart(filteredData) { point in
                LineMark(x: .value("Date", point.label), y: .value("Water", point.waterMl))
                    .foregroundStyle(.blue).interpolationMethod(.catmullRom)
                AreaMark(x: .value("Date", point.label), y: .value("Water", point.waterMl))
                    .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.3), .blue.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                PointMark(x: .value("Date", point.label), y: .value("Water", point.waterMl))
                    .foregroundStyle(.blue).symbolSize(30)
            }
            .frame(height: 180)
            .chartYScale(domain: 0 ... Double(maxWaterValue))
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(AppColors.textTertiary .opacity(0.3)); AxisValueLabel().foregroundStyle(AppColors.textTertiary ) } }
            .chartXAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(AppColors.textTertiary .opacity(0.15))
                    AxisValueLabel().foregroundStyle(AppColors.textTertiary )
                }
            }
            .chartXSelection(
                value: Binding<String?>(
                    get: { nil },
                    set: { label in
                        guard canTap,
                              let label,
                              filteredData.contains(where: { $0.label == label })
                        else {
                            return
                        }

                        togglePopover(for: label)
                    }
                )
            )
            .chartScrollableAxes(.horizontal)
            .chartScrollPosition(initialX: initialScrollX)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let selectedPoint,
                       let plotFrame = proxy.plotFrame,
                       let xPosition = proxy.position(forX: selectedPoint.label),
                       let yPosition = proxy.position(forY: selectedPoint.waterMl) {
                        let plotArea = geometry[plotFrame]

                        WaterSelectionPopover(
                            point: selectedPoint,
                            preferredUnits: prefsStore.preferredUnits,
                            onShowDetails: { openDayDetail(for: selectedPoint) }
                        )
                        .position(
                            x: plotArea.minX + xPosition,
                            y: max(plotArea.minY + 52, plotArea.minY + yPosition - 62)
                        )
                    }
                }
                .clipped()
            }
            Text(valueDescription)
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)
        }
        .padding().appCardSurface()
    }

    private var selectedPoint: ChartDataPoint? {
        guard let selectedPointLabel else { return nil }
        return filteredData.first { $0.label == selectedPointLabel }
    }

    private func togglePopover(for label: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedPointLabel = selectedPointLabel == label ? nil : label
        }
    }

    private func openDayDetail(for point: ChartDataPoint) {
        //selectedPointLabel = nil
        onBarTap?(point)
    }

    /// Show only points that actually have water, so deleted-water hours
    /// don't leave ghost points on the x-axis. Display-only.
    private var filteredData: [ChartDataPoint] {
        data.filter { $0.waterMl > 0 }
    }

    private var maxWaterValue: Int {
        let max = data.map { $0.waterMl }.max() ?? 0
        if max == 0 { return 2000 }
        return max + (max * 20 / 100)
    }
}

private struct WaterSelectionPopover: View {
    let point: ChartDataPoint
    let preferredUnits: PreferredUnits
    let onShowDetails: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(point.date, format: .dateTime.weekday(.abbreviated))
                .font(.caption.weight(.medium))
                .foregroundStyle(AppColors.textSecondary)

            Label(
                UnitConversion.formatAmount(
                    grams: point.waterMl,
                    unit: "ml",
                    preferred: preferredUnits
                , locale: locale),
                systemImage: "drop.fill"
            )
            .font(.subheadline.weight(.bold))
            .foregroundStyle(AppColors.textPrimary)
            .symbolRenderingMode(.hierarchical)

            Button(action: onShowDetails) {
                Label("Show details", systemImage: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the daily details")
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .fixedSize()
        .transition(.opacity.combined(with: .scale(scale: 0.95)))
    }
}
