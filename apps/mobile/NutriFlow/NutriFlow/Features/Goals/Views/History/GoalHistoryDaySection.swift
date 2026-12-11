
import SwiftUI

struct GoalHistoryDaySection: View {
    @Environment(\.locale) private var locale
    let group: GoalHistoryDayGroup
    let dayStart: Date?

    @Binding var expanded: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(dayTitle(group.date))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textTertiary)
                .padding(.leading, 2)

            VStack(spacing: 10) {
                ForEach(group.events) { event in
                    GoalHistoryCard(
                        event: event,
                        dayStart: dayStart,
                        expanded: $expanded
                    )
                }
            }
        }
    }

    private func dayTitle(_ date: Date) -> String {
        let calendar = AppDate.calendar

        if calendar.isDateInToday(date) {
            return AppLocalization.string("Today", locale: locale)
        }

        if calendar.isDateInYesterday(date) {
            return AppLocalization.string("Yesterday", locale: locale)
        }

        return AppDate.displayFormatter("d MMM yyyy", locale: locale)
            .string(from: date)
    }
}

