
import SwiftUI
import Charts

struct CaloriesChartView: View {
    @Environment(\.locale) private var locale

    let data: [ChartDataPoint]
    let total: Double
    let valueDescription: String
    let canTap: Bool
    let onBarTap: ((ChartDataPoint) -> Void)?
    let initialScrollX: String

    @State private var prefsStore = PreferencesStore.shared
    @State private var selectedPointLabel: String?

    init(
        data: [ChartDataPoint],
        total: Double,
        valueDescription: String,
        canTap: Bool = false,
        onBarTap: ((ChartDataPoint) -> Void)? = nil,
        initialScrollX: String = ""
    ) {
        self.data = data
        self.total = total
        self.valueDescription = valueDescription
        self.canTap = canTap
        self.onBarTap = onBarTap
        self.initialScrollX = initialScrollX
        _selectedPointLabel = State(
            initialValue: canTap
                ? data.last(where: { $0.calories > 0 })?.label
                : nil
        )
    }

    var body: some View {

        VStack(alignment: .leading, spacing: 12) {

            HStack {

                Image(systemName: "flame.fill")
                    .foregroundColor(.orange)

                Text("Calories (Total)")
                    .font(.headline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()

                Text(
                    UnitConversion.formatEnergy(
                        kcal: total,
                        preferred: prefsStore.preferredUnits
                    , locale: locale)
                )
                .font(.subheadline)
                .foregroundColor(AppColors.textSecondary)
            }

            Chart(filteredData) { point in

                BarMark(
                    x: .value("Date", point.label),
                    y: .value("Calories", point.calories),
                    width: .fixed(16)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [.orange, .red],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(4)
            }
            .frame(height: 180)
            .chartYScale(domain: 0 ... Double(maxYValue))

            .chartYAxis {
                AxisMarks(
                    position: .leading,
                    values: .automatic(desiredCount: 5)
                ) { _ in

                    AxisGridLine()
                        .foregroundStyle(
                            AppColors.textTertiary.opacity(0.3)
                        )

                    AxisValueLabel()
                        .foregroundStyle(AppColors.textTertiary)
                }
            }

            .chartXAxis {
                AxisMarks { _ in

                    AxisGridLine()
                        .foregroundStyle(
                            AppColors.textTertiary.opacity(0.15)
                        )

                    AxisValueLabel()
                        .foregroundStyle(AppColors.textTertiary)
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
                       let yPosition = proxy.position(forY: selectedPoint.calories) {
                        let plotArea = geometry[plotFrame]

                        selectionPopover(for: selectedPoint)
                            .position(
                                x: plotArea.minX + xPosition,
                                y: max(plotArea.minY + 44, plotArea.minY + yPosition - 56)
                            )
                    }
                }
                .clipped()
            }

            Text(valueDescription)
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)
        }
        .padding()
        .appCardSurface()
    }

    // MARK: - Selection Popover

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

    @ViewBuilder
    private func selectionPopover(
        for point: ChartDataPoint
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(point.date, format: .dateTime.weekday(.abbreviated))
                .font(.caption.weight(.medium))
                .foregroundStyle(AppColors.textSecondary)

            Label(
                UnitConversion.formatEnergy(
                    kcal: point.calories,
                    preferred: prefsStore.preferredUnits
                , locale: locale),
                systemImage: "flame.fill"
            )
            .font(.subheadline.weight(.bold))
            .foregroundStyle(AppColors.textPrimary)
            .symbolRenderingMode(.hierarchical)

            Button {
                openDayDetail(for: point)
            } label: {
                Label("Show details", systemImage: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the daily details")

        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .fixedSize()
        .transition(.opacity.combined(with: .scale(scale: 0.95)))
    }


    // MARK: - Chart Data

    private var filteredData: [ChartDataPoint] {
        data.filter { $0.calories > 0 }
    }

    private var maxYValue: Double {

        let max = data.map(\.calories).max() ?? 0

        if max == 0 {
            return 1_000
        }

        return max * 1.45
    }
}
#Preview("Calories Chart") {
    CaloriesChartView(
        data: [
            ChartDataPoint(
                date: Date(timeIntervalSince1970: 1_795_132_800),
                label: "Mon",
                calories: 1_840,
                protein: 112,
                fat: 64,
                carbs: 188,
                waterMl: 2_100
            ),
            ChartDataPoint(
                date: Date(timeIntervalSince1970: 1_795_219_200),
                label: "Tue",
                calories: 2_220,
                protein: 128,
                fat: 72,
                carbs: 236,
                waterMl: 2_300
            ),
            ChartDataPoint(
                date: Date(timeIntervalSince1970: 1_795_305_600),
                label: "Wed",
                calories: 1_560,
                protein: 96,
                fat: 54,
                carbs: 164,
                waterMl: 1_800
            ),
            ChartDataPoint(
                date: Date(timeIntervalSince1970: 1_795_392_000),
                label: "Thu",
                calories: 2_010,
                protein: 120,
                fat: 68,
                carbs: 208,
                waterMl: 2_200
            )
        ],
        total: 7_630,
        valueDescription: "Daily intake",
        canTap: true,
        initialScrollX: "Mon"
    )
    .padding()
    .background(AppColors.background)
}
