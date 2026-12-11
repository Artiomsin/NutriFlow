import SwiftUI

struct RingProgressView: View {
    let pct: Int
    let color: Color
    let icon: String
    let title: LocalizedStringResource
    let value: String
    let unit: LocalizedStringResource
    var compact: Bool = false

    private var progress: Double {
        Double(min(max(pct, 0), 100)) / 100.0
    }

    // The arc is capped at a full circle, but the number must stay truthful.
    private var percentText: String {
        "\(max(pct, 0))%"
    }

    var body: some View {
        if compact {
            compactBody
        } else {
            regularBody
        }
    }

    private var compactBody: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: SwiftUI.StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(color)
            }
            .frame(width: 40, height: 40)

            Text(percentText)
                .font(.caption2.bold())
                .foregroundColor(color)

            Text(title)
                .font(.caption2)
                .foregroundColor(AppColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var regularBody: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: SwiftUI.StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(color)
            }
            .frame(width: 56, height: 56)
            .shadow(color: color.opacity(0.3), radius: 4)

            Text(percentText)
                .font(.caption.bold())
                .foregroundColor(color)

            Text(title)
                .font(.caption2)
                .foregroundColor(AppColors.textSecondary)

            HStack(spacing: 2) {
                Text(value)
                    .font(.caption2.bold())
                    .foregroundColor(AppColors.textPrimary)
                Text(unit)
                    .font(.caption2)
                    .foregroundColor(AppColors.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .appCardSurface()
    }
}
