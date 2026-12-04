import SwiftUI

/// List of preset portions shared by the Add Food and Edit Food forms.
///
/// Passing an `onSelect` handler makes every portion tappable (used to fill the
/// weight field). The selected row uses a soft accent tint and outline instead
/// of a solid fill, so it reads well in both light and dark themes.
struct ServingPresetGrid: View {
    let servings: [FoodServing]
    let amountText: (FoodServing) -> String
    var selectedID: String?
    var onSelect: ((FoodServing) -> Void)?

    init(
        servings: [FoodServing],
        selectedID: String? = nil,
        onSelect: ((FoodServing) -> Void)? = nil,
        amountText: @escaping (FoodServing) -> String
    ) {
        self.servings = servings
        self.selectedID = selectedID
        self.onSelect = onSelect
        self.amountText = amountText
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(servings) { serving in
                if let onSelect {
                    Button {
                        onSelect(serving)
                    } label: {
                        row(for: serving, isSelected: serving.id == selectedID)
                    }
                    .buttonStyle(.plain)
                } else {
                    row(for: serving, isSelected: serving.id == selectedID)
                }
            }
        }
    }

    private func row(for serving: FoodServing, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: serving.isPersonal ? "person.fill" : "fork.knife")
                .font(.caption.weight(.bold))
                .foregroundStyle(isSelected ? AppColors.accent : AppColors.textTertiary)
                .frame(width: 32, height: 32)
                .background(
                    (isSelected ? AppColors.accent : AppColors.textTertiary).opacity(0.12),
                    in: .circle
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(serving.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? AppColors.accent : AppColors.textPrimary)
                    .lineLimit(1)

                Text(amountText(serving))
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if onSelect != nil {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.body)
                    .foregroundStyle(
                        isSelected ? AppColors.accent : AppColors.textTertiary.opacity(0.5)
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .fill(isSelected ? AppColors.accent.opacity(0.10) : AppColors.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .stroke(
                    isSelected ? AppColors.accent.opacity(0.45) : AppColors.border.opacity(0.4),
                    lineWidth: isSelected ? 1 : 0.5
                )
        )
        .contentShape(Rectangle())
    }
}
