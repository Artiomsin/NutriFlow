import SwiftUI

struct PeriodSelectorView: View {
    @Environment(\.locale) private var locale
    let selectedPeriod: PeriodType
    let fromDate: Date
    let toDate: Date
    let onPeriodChange: (PeriodType) -> Void
    let onCustomRange: (Date, Date) -> Void
    @State private var showDatePicker = false
    @State private var tempFromDate = AppDate.calendar.date(byAdding: .day, value: -3, to: Date()) ?? Date()
    @State private var tempToDate = Date()
    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PeriodType.allCases, id: \.self) { period in
                        PeriodChip(
                            title: period.displayName,
                            isSelected: selectedPeriod == period,
                            allowsReselect: period == .custom
                        ) {
                            if period == .custom {
                                showDatePicker = true
                            } else {
                                guard period != selectedPeriod else { return }
                                onPeriodChange(period)
                            }
                        }
                    }
                }
            }
            if selectedPeriod == .custom {
                Text("\(formatDate(fromDate)) - \(formatDate(toDate))")
                    .font(.caption)
                    .foregroundColor(AppColors.textSecondary)
            }
        }
        .sheet(isPresented: $showDatePicker) {
            DateRangePickerSheet(fromDate: $tempFromDate, toDate: $tempToDate) { from, to in
                onCustomRange(from, to)
                showDatePicker = false
            }
        }
        .onChange(of: showDatePicker) { _, newValue in
            if newValue { tempFromDate = fromDate; tempToDate = toDate }
        }
    }
    private func formatDate(_ date: Date) -> String {
        AppDate.displayFormatter("MMM d", locale: locale).string(from: date)
    }
}
struct PeriodChip: View {
    @Environment(\.locale) private var locale
    let title: LocalizedStringResource
    let isSelected: Bool
    var allowsReselect = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? AppColors.accentOnPrimary : AppColors.textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? AppColors.accent : AppColors.surface)
                .cornerRadius(20)
        }
        .disabled(isSelected && !allowsReselect)
        .accessibilityHint(accessibilityHint)
    }

    private var accessibilityHint: Text {
        if isSelected {
            return allowsReselect ? Text("Change custom date range") : Text("Current period")
        }
        return Text("\(title) period")
    }
}

struct DateRangePickerSheet: View {
    @Environment(\.locale) private var locale
    @Binding var fromDate: Date
    @Binding var toDate: Date
    let onApply: (Date, Date) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background.ignoresSafeArea()
                    VStack(spacing: 12) {
                    CustomCalendarView(fromDate: $fromDate, toDate: $toDate)

                    Text("\(formatDate(fromDate)) — \(formatDate(toDate))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColors.textPrimary)

                    Button("Apply") {
                        onApply(fromDate, toDate)
                    }
                    .font(.headline)
                    .foregroundColor(AppColors.accentOnPrimary)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(AppColors.accent)
                    .cornerRadius(12)
                }
                .padding(.horizontal)
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Select Date Range")
                        .font(.headline.weight(.semibold))
                        .foregroundColor(AppColors.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(AppColors.textSecondary)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    private func formatDate(_ date: Date) -> String {
        AppDate.displayFormatter("MMM d", locale: locale).string(from: date)
    }
}


#Preview {
    PeriodSelectorPreviewContent()
}
struct PeriodSelectorPreviewContent: View {
    @State private var selectedPeriod: PeriodType = .week
    @State private var fromDate = AppDate.calendar.date(byAdding: .day, value: -3, to: Date()) ?? Date()
    @State private var toDate = Date()
    var body: some View {
        ZStack {
            AppColors.background.ignoresSafeArea()
            PeriodSelectorView(
                selectedPeriod: selectedPeriod,
                fromDate: fromDate,
                toDate: toDate,
                onPeriodChange: { selectedPeriod = $0 },
                onCustomRange: { from, to in
                    fromDate = from
                    toDate = to
                    selectedPeriod = .custom
                }
            )
            .padding()
        }
        .preferredColorScheme(.dark)
    }
}
