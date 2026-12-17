import SwiftUI

struct FoodCategoryFilterBar: View {
    let filters: [(filter: FoodCatalogFilter, title: String, count: Int, color: Color)]
    @Binding var selection: FoodCatalogFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("food_manager.categories")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(filters, id: \.filter) { item in
                        Button {
                            selection = item.filter
                        } label: {
                            Text("\(item.title) \(item.count, format: .number)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(selection == item.filter ? .white : AppColors.textPrimary)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(
                                    selection == item.filter ? item.color : AppColors.surface,
                                    in: .capsule
                                )
                                .overlay {
                                    Capsule()
                                        .stroke(
                                            selection == item.filter ? item.color : AppColors.border,
                                            lineWidth: 1
                                        )
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(item.title))
                        .accessibilityValue(Text(item.count, format: .number))
                        .accessibilityAddTraits(selection == item.filter ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }
}
