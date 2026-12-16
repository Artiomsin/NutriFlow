
import SwiftUI

struct CategoryFoodCard: View {
    @Environment(\.locale) private var locale

    let food: CatalogFood
    let isSelecting: Bool
    let isSelected: Bool
    let accentColor: Color
    let showsCategory: Bool
    let categoryDisplayName: String?
    let categoryIcon: String?
    let categoryColor: Color?
    let reservesEditSpace: Bool

    init(
        food: CatalogFood,
        isSelecting: Bool,
        isSelected: Bool,
        accentColor: Color,
        showsCategory: Bool = false,
        categoryDisplayName: String? = nil,
        categoryIcon: String? = nil,
        categoryColor: Color? = nil,
        reservesEditSpace: Bool = false
    ) {
        self.food = food
        self.isSelecting = isSelecting
        self.isSelected = isSelected
        self.accentColor = accentColor
        self.showsCategory = showsCategory
        self.categoryDisplayName = categoryDisplayName
        self.categoryIcon = categoryIcon
        self.categoryColor = categoryColor
        self.reservesEditSpace = reservesEditSpace
    }

    private var isPersonal: Bool {
        food.source == "user"
    }

    private var categoryLabel: String {
        let categoryName = categoryDisplayName ?? food.categoryName

        guard let categoryName = categoryName?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !categoryName.isEmpty else {
            return AppLocalization.string("Uncategorized", locale: locale)
        }

        return categoryName
    }

    private var categoryBadgeColor: Color {
        categoryColor ?? accentColor
    }

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
            }

            foodImage

            VStack(alignment: .leading, spacing: 7) {
                Text(food.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(2)
                    .padding(.trailing, reservesEditSpace ? 40 : 0)

                HStack(spacing: 6) {
                    Text(isPersonal ? "Personal" : "System")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isPersonal ? accentColor : AppColors.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            (isPersonal ? accentColor : AppColors.surfaceSecondary)
                                .opacity(isPersonal ? 0.12 : 1),
                            in: .capsule
                        )

                    Text("\(food.caloriesPer100g.formatted(.number.precision(.fractionLength(0)).locale(locale))) kcal · 100 g")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                if showsCategory {
                    categoryBadge
                }

                HStack(spacing: 5) {
                    nutrientBadge(
                        title: "P",
                        value: food.proteinPer100g ?? 0,
                        color: AppColors.success
                    )

                    nutrientBadge(
                        title: "F",
                        value: food.fatPer100g ?? 0,
                        color: .orange
                    )

                    nutrientBadge(
                        title: "C",
                        value: food.carbsPer100g ?? 0,
                        color: .blue
                    )
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? accentColor.opacity(0.10) : AppColors.surface,
            in: .rect(cornerRadius: AppRadius.medium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .stroke(
                    isSelected ? accentColor.opacity(0.70) : AppColors.border.opacity(0.70),
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var categoryBadge: some View {
        Label(categoryLabel, systemImage: categoryIcon ?? "tag.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(categoryBadgeColor)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(categoryBadgeColor.opacity(0.12), in: .capsule)
            .overlay {
                Capsule()
                    .stroke(categoryBadgeColor.opacity(0.35), lineWidth: 1)
            }
    }

    @ViewBuilder
    private var foodImage: some View {
        if let url = food.imageUrl.flatMap(ImageURLResolver.resolve) {
            ZStack {
                FoodImagePlaceholder(cornerRadius: 12, iconSize: 25)
                NutriflowImage(url: url)
            }
            .frame(width: 64, height: 64)
            .clipShape(.rect(cornerRadius: 12))
        } else {
            FoodImagePlaceholder(cornerRadius: 12, iconSize: 25)
                .frame(width: 64, height: 64)
        }
    }

    private func nutrientBadge(title: String, value: Double, color: Color) -> some View {
        Text("\(title) \(value.formatted(.number.precision(.fractionLength(1)).locale(locale))) \(UnitConversion.localizedUnitLabel("g", locale: locale))")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: .capsule)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private var accessibilityLabel: String {
        let source = AppLocalization.serverText(isPersonal ? "Personal" : "System", locale: locale)
        let categoryDescription = showsCategory
            ? AppLocalization.string(", category \(categoryLabel)", locale: locale)
            : ""
        return AppLocalization.string(
            "\(food.name), \(source) food\(categoryDescription), \(food.caloriesPer100g.formatted(.number.precision(.fractionLength(0)).locale(locale))) calories per 100 grams.",
            locale: locale
        )
    }
}
