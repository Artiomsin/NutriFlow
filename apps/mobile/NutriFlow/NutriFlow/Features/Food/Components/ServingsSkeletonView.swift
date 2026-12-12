import SwiftUI

/// Loading placeholder for serving lists. Mirrors PersonalServingCard
/// (44pt icon, two text lines, amount capsule) so content does not jump
/// when real portions arrive.
struct ServingsListSkeleton: View {
    var rowCount: Int = 3

    var body: some View {
        VStack(spacing: 16) {
            ForEach(0..<rowCount, id: \.self) { _ in
                HStack(spacing: 14) {
                    SkeletonBlock(width: 44, height: 44, cornerRadius: 22)

                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(width: 150, height: 16)
                        SkeletonBlock(width: 104, height: 12)
                    }

                    Spacer(minLength: 0)

                    SkeletonBlock(width: 76, height: 32, cornerRadius: 16)
                    SkeletonBlock(width: 12, height: 12, cornerRadius: 4)
                }
                .padding(16)
                .background(
                    AppColors.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
            }
        }
        .skeletonShimmer(cornerRadius: 20)
    }
}

/// Loading placeholder for preset-portion rows inside form cards.
/// Mirrors ServingPresetGrid rows (32pt icon, name + amount lines).
struct ServingPresetRowsSkeleton: View {
    var rowCount: Int = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<rowCount, id: \.self) { _ in
                HStack(spacing: 12) {
                    SkeletonBlock(width: 32, height: 32, cornerRadius: 16)

                    VStack(alignment: .leading, spacing: 5) {
                        SkeletonBlock(width: 120, height: 14)
                        SkeletonBlock(width: 64, height: 11)
                    }

                    Spacer(minLength: 0)

                    SkeletonBlock(width: 20, height: 20, cornerRadius: 10)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    AppColors.surface,
                    in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                )
            }
        }
        .skeletonShimmer(cornerRadius: AppRadius.medium)
    }
}
