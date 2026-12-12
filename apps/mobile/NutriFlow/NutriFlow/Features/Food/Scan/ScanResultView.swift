import SwiftUI
import Kingfisher
import UIKit

struct ScanResultView: View {

    @State private var viewModel: ScanResultViewModel
    @State private var isActive = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private enum Field: Hashable {
        case name(UUID)
        case barcodeWater(UUID)
        case waterAmount(UUID)
        case grams(UUID)
        case calories(UUID)
        case protein(UUID)
        case fat(UUID)
        case carbs(UUID)
    }

    @FocusState private var focusedField: Field?

    let onFinished: () -> Void

    init(viewModel: ScanResultViewModel, onFinished: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onFinished = onFinished
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerSection

                if let categoriesError = viewModel.categoriesError {
                    ErrorView(error: categoriesError) {
                        viewModel.retryCategories()
                    }
                }

                ForEach(viewModel.items) { item in
                    switch item {
                    case .food(let food):
                        itemRow(food)

                    case .water(let water):
                        waterRow(water)
                    }
                }

                if let error = viewModel.error {
                    ErrorView(error: error)
                }

            }
            .padding(.horizontal, AppSpacing.paddingHorizontal)
            .padding(.top, 12)
            .padding(.bottom, 30)
            .dismissKeyboardOnTap(focus: $focusedField)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            addToDiaryButton
                .padding(.horizontal, AppSpacing.paddingHorizontal)
                .padding(.vertical, 10)
                .background(AppColors.background)
                .overlay(alignment: .top) {
                    Divider()
                        .overlay(AppColors.border)
                }
        }
        // Keep the action bar fixed; the keyboard intentionally covers it
        // while a person edits a field instead of moving it above the keyboard.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Recalculate macros once when the weight field loses focus, instead of
        // on every keystroke.
        .onChange(of: focusedField) { oldValue, newValue in
            guard oldValue != newValue,
                  case .grams(let id)? = oldValue else { return }
            viewModel.commitGrams(id: id)
        }
        .background(AppColors.background)
        .navigationTitle("Scan Result")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isActive = true
            viewModel.trackScreenView()
        }
        .task {
            await viewModel.loadPersonalPortionsIfNeeded()
        }
        .sheet(item: portionSheetBinding) { target in
            ScanPortionSheet(viewModel: viewModel, target: target)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onDisappear {
            isActive = false
            focusedField = nil
        }
    }

    private var portionSheetBinding: Binding<ScanResultViewModel.PortionTarget?> {
        Binding(
            get: { viewModel.portionTarget },
            set: { viewModel.portionTarget = $0 }
        )
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 12) {
                        resultImage
                        ScanResultHeaderText()
                    }
                } else {
                    HStack(alignment: .center, spacing: 14) {
                        resultImage
                        ScanResultHeaderText()
                            .layoutPriority(1)
                    }
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2),
                spacing: 10
            ) {
                ScanSummaryStat(
                    title: "Cal",
                    value: viewModel.totalCaloriesText,
                    systemImage: "flame.fill",
                    tint: .orange
                )

                if viewModel.totalFoodGrams > 0 {
                    ScanSummaryStat(
                        title: "Weight",
                        value: viewModel.totalGramsText,
                        systemImage: "scalemass.fill",
                        tint: AppColors.accent
                    )
                }

                if let foodMl = viewModel.totalFoodMlText {
                    ScanSummaryStat(
                        title: "Amount",
                        value: foodMl,
                        systemImage: "cup.and.saucer.fill",
                        tint: AppColors.accent
                    )
                }

                if viewModel.totalWaterMl > 0 {
                    ScanSummaryStat(
                        title: "Water",
                        value: "\(viewModel.totalWaterMl) ml",
                        systemImage: "drop.fill",
                        tint: .blue
                    )
                }
            }

            if viewModel.showsItemLimitNotice {
                Label(
                    "Only the first 8 items are shown. Log the rest separately.",
                    systemImage: "info.circle"
                )
                .font(.footnote)
                .foregroundStyle(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .modifier(ScanCardSurface(showsSelection: false))
    }

    @ViewBuilder
    private var resultImage: some View {
        if let image = viewModel.previewImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(AppColors.border, lineWidth: 1)
                }
                .accessibilityHidden(true)
        } else if let imageURL = viewModel.selectedFoodItems.first?.imageURL {
            NutriflowImage(url: imageURL)
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(AppColors.border, lineWidth: 1)
                }
                .accessibilityLabel("Product photo")
        }
    }

    @ViewBuilder
    private func fieldErrors(for itemID: UUID, fields: [String]) -> some View {
        let messages = fields.compactMap { viewModel.fieldError(for: itemID, field: $0) }
        if !messages.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(AppColors.error)
                }
            }
        }
    }

    @ViewBuilder
    private func itemRow(_ item: EditableScanFood) -> some View {
        if item.isWaterTracking {
            barcodeWaterRow(item)
        } else {
            foodItemRow(item)
        }
    }

    private var focusableFields: [Field] {
        viewModel.items.flatMap { item -> [Field] in
            switch item {
            case .food(let food):
                if food.isWaterTracking {
                    return [.barcodeWater(food.id)]
                }

                return [
                    .name(food.id),
                    .calories(food.id),
                    .protein(food.id),
                    .fat(food.id),
                    .carbs(food.id),
                    .grams(food.id)
                ]

            case .water(let water):
                return [.waterAmount(water.id)]
            }
        }
    }


    private func foodItemRow(_ item: EditableScanFood) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                itemThumbnail(item)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Image(systemName: "pencil.line")
                            .font(.caption)
                            .foregroundColor(AppColors.accent)

                        TextField("Food name", text: Binding(
                            get: { item.nameText },
                            set: { viewModel.updateName(id: item.id, $0) }
                        ))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppColors.textPrimary)
                        .tint(AppColors.accent)
                        .focused($focusedField, equals: .name(item.id))
                        .submitLabel(.next)
                        .onSubmit {
                            keyboardMoveFocus(in: focusableFields, focus: $focusedField, by: 1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.small)
                            .fill(AppColors.surfaceSecondary)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.small)
                                    .stroke(AppColors.border, lineWidth: 1)
                            )
                    )

                    sourceBadge(item)
                    categoryPicker(item)
                }

                Spacer()
            }

            Divider()
                .overlay(AppColors.border)

            macroFields(item)

            HStack(alignment: .bottom, spacing: 10) {
                if viewModel.canOfferPortions(for: item) {
                    portionChip(item)
                }

                Spacer(minLength: 8)
                weightField(item)
            }

            if viewModel.hasInvalidWeight(item) {
                Text("Enter a weight to save this item.")
                    .font(.caption)
                    .foregroundStyle(AppColors.error)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            trackingModePicker(item)

            fieldErrors(
                for: item.id,
                fields: ["name", "grams", "calories", "protein", "fat", "carbs"]
            )
        }
        .padding(18)
        .modifier(ScanCardSurface(isSelected: item.isSelected))
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture {
            viewModel.toggle(id: item.id)
        }
        .accessibilityAddTraits(.isButton)
    }

    private func barcodeWaterRow(_ item: EditableScanFood) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                itemThumbnail(item)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.headline)
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(2)

                    Text("Will be added to Water Tracking")
                        .font(.footnote)
                        .foregroundStyle(AppColors.textSecondary)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Amount")
                        .font(.footnote.bold())
                        .foregroundStyle(AppColors.accent)

                    HStack(spacing: 4) {
                        TextField(
                            "0",
                            text: Binding(
                                get: { item.waterAmountMlText },
                                set: { viewModel.updateBarcodeWaterAmount(id: item.id, $0) }
                            )
                        )
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .barcodeWater(item.id))
                        .multilineTextAlignment(.center)
                        .frame(width: 48)

                        Text("ml")
                            .font(.footnote.bold())
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 36)
                    .background(
                        AppColors.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: AppRadius.small)
                    )
                }
            }

            trackingModePicker(item)
            fieldErrors(for: item.id, fields: ["waterAmountMl"])
        }
        .padding(18)
        .modifier(ScanCardSurface(isSelected: item.isSelected))
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture {
            viewModel.toggle(id: item.id)
        }
        .accessibilityAddTraits(.isButton)
    }

    private func trackingModePicker(_ item: EditableScanFood) -> some View {
        Picker(
            "Add as",
            selection: Binding(
                get: { item.trackingMode },
                set: { viewModel.setTrackingMode(id: item.id, $0) }
            )
        ) {
            Text("Food").tag(EditableScanFood.TrackingMode.food)
            Text("Water").tag(EditableScanFood.TrackingMode.water)
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Add scanned product as")
    }

    @ViewBuilder
    private func categoryPicker(_ item: EditableScanFood) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Button("None") { viewModel.setCategory(id: item.id, nil) }

                Section("My Categories") {
                    ForEach(viewModel.categories.filter(\.isPersonal)) { category in
                        Button {
                            viewModel.setCategory(id: item.id, category)
                        } label: {
                            Label(category.name, systemImage: category.icon ?? "tag.fill")
                        }
                    }
                }

                Section("System Categories") {
                    ForEach(viewModel.categories.filter { !$0.isPersonal }) { category in
                        Button {
                            viewModel.setCategory(id: item.id, category)
                        } label: {
                            Label(category.name, systemImage: category.icon ?? "tag.fill")
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "tag")
                        .font(.footnote)
                    Text(item.categoryName ?? "Choose a category")
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(item.categoryName == nil ? AppColors.textSecondary : AppColors.textPrimary)
            }

            if item.categoryID == nil, let suggestion = item.suggestedCategoryName {
                HStack(spacing: 5) {
                    Image(systemName: "lightbulb")
                    Text("Suggested by product: \(suggestion)")
                }
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)

                Button {
                    Task { await viewModel.createSuggestedCategory(for: item.id) }
                } label: {
                    if viewModel.creatingSuggestedCategoryID == item.id {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Create \(suggestion)", systemImage: "plus.circle")
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.accent)
                .disabled(viewModel.creatingSuggestedCategoryID != nil)
                .accessibilityLabel("Create personal category \(suggestion)")
            } else if item.categoryID == nil {
                Text("Will be saved without a category")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
        .onAppear { Task { await viewModel.loadCategories() } }
    }

    private func waterRow(_ item: EditableScanWater) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
            Image(systemName: "drop.fill")
                .font(.title)
                .foregroundStyle(.blue)
                .frame(width: 64, height: 64)
                .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Water")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppColors.textPrimary)
                Text("Will be added to Water Tracking")
                    .font(.footnote)
                    .foregroundColor(AppColors.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("Amount")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColors.accent)
                HStack(spacing: 4) {
                    TextField("0", text: Binding(
                        get: { item.amountMlText },
                        set: { viewModel.updateWaterAmount(id: item.id, $0) }
                    ))
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .waterAmount(item.id))
                    .multilineTextAlignment(.center)
                    .frame(width: 52)

                    Text("ml")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .frame(height: 36)
                .background(AppColors.surfaceSecondary, in: RoundedRectangle(cornerRadius: AppRadius.small))
            }
            }
            fieldErrors(for: item.id, fields: ["amountMl"])

            if let confidence = item.confidence, confidence < 0.6 {
                Text("Low confidence — this may not be water.")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }

            Button {
                viewModel.convertWaterToFood(id: item.id)
            } label: {
                Label("Not water? Change type", systemImage: "arrow.triangle.swap")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(AppColors.accent)
            .accessibilityLabel("Change this water item to food")
        }
        .padding(18)
        .modifier(ScanCardSurface(isSelected: item.isSelected))
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture {
            viewModel.toggle(id: item.id)
        }
        .accessibilityAddTraits(.isButton)
    }

    private func sourceBadge(_ item: EditableScanFood) -> some View {
        let title: LocalizedStringKey
        let systemImage: String
        let tint: Color

        switch item.dataSourceBadge {
        case .catalog:
            title = "From catalog"
            systemImage = "books.vertical.fill"
            tint = AppColors.accent
        case .ai:
            title = "AI estimate"
            systemImage = "sparkles"
            tint = AppColors.textSecondary
        case .edited:
            title = "Edited manually"
            systemImage = "pencil"
            tint = AppColors.textSecondary
        }

        return Label(title, systemImage: systemImage)
            .font(.footnote.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(title)
    }

    private func portionChip(_ item: EditableScanFood) -> some View {
        Button {
            focusedField = nil
            viewModel.openPortions(for: item.id)
        } label: {
            Label("Portion", systemImage: "fork.knife")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppColors.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func weightField(_ item: EditableScanFood) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text("Weight")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppColors.accent)

            HStack(spacing: 4) {
                TextField("0", text: Binding(
                    get: { item.gramsText },
                    set: { viewModel.updateGramsText(id: item.id, $0) }
                ))
                .keyboardType(.decimalPad)
                .focused($focusedField, equals: .grams(item.id))
                .multilineTextAlignment(.center)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(AppColors.textPrimary)
                .tint(AppColors.accent)
                .frame(width: 50)

                Text(UnitConversion.displayUnit(for: item.baseUnit, preferred: viewModel.preferredUnits))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColors.accent.opacity(0.85))
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .fixedSize()
            .background(
                RoundedRectangle(cornerRadius: AppRadius.small)
                    .fill(AppColors.surfaceSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.small)
                            .stroke(AppColors.accent.opacity(0.35), lineWidth: 1)
                    )
            )
        }
    }

    private func macroFields(_ item: EditableScanFood) -> some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: 8),
                // Two columns keep the nutrition inputs readable in every
                // supported app language. At accessibility sizes, one column
                // avoids truncating localized labels and units.
                count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
            ),
            spacing: 10
        ) {
            macroField(
                field: .calories(item.id),
                label: "Cal",
                unit: UnitConversion.localizedUnitLabel(viewModel.preferredUnits.energy == .kj ? "kJ" : "kcal", locale: AppLocale.current),
                color: .orange,
                text: Binding(
                    get: { item.caloriesText },
                    set: { viewModel.updateCaloriesText(id: item.id, $0) }
                )
            )

            macroField(
                field: .protein(item.id),
                label: "Protein",
                unit: UnitConversion.localizedUnitLabel(viewModel.preferredUnits.weight == .imperial ? "oz" : "g", locale: AppLocale.current),
                color: Color(red: 0.9, green: 0.3, blue: 0.3),
                text: Binding(
                    get: { item.proteinText },
                    set: { viewModel.updateMacroText(id: item.id, field: .protein, $0) }
                )
            )

            macroField(
                field: .fat(item.id),
                label: "Fat",
                unit: UnitConversion.localizedUnitLabel(viewModel.preferredUnits.weight == .imperial ? "oz" : "g", locale: AppLocale.current),
                color: Color(red: 0.2, green: 0.5, blue: 0.9),
                text: Binding(
                    get: { item.fatText },
                    set: { viewModel.updateMacroText(id: item.id, field: .fat, $0) }
                )
            )

            macroField(
                field: .carbs(item.id),
                label: "Carbs",
                unit: UnitConversion.localizedUnitLabel(viewModel.preferredUnits.weight == .imperial ? "oz" : "g", locale: AppLocale.current),
                color: Color(red: 0.2, green: 0.7, blue: 0.3),
                text: Binding(
                    get: { item.carbsText },
                    set: { viewModel.updateMacroText(id: item.id, field: .carbs, $0) }
                )
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func macroField(
        field: Field,
        label: LocalizedStringKey,
        unit: String,
        color: Color,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            HStack(spacing: 4) {
                TextField("0", text: text)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: field)
                    .multilineTextAlignment(.center)
                    .font(.body.bold())
                    .foregroundStyle(AppColors.textPrimary)
                    .tint(AppColors.accent)

                Text(unit)
                    .font(.footnote.bold())
                    .foregroundStyle(color.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.small)
                    .fill(AppColors.surfaceSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.small)
                            .stroke(color.opacity(0.35), lineWidth: 1)
                    )
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func itemThumbnail(_ item: EditableScanFood) -> some View {
        ZStack {
            FoodImagePlaceholder(cornerRadius: 16, iconSize: 24)

            if let url = item.imageURL {
                NutriflowImage(url: url)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var addToDiaryButton: some View {
        Button {
            focusedField = nil
            Task {
                guard await viewModel.addToDiary() else { return }
                if isActive { onFinished() }
            }
        } label: {
            HStack(spacing: 8) {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppColors.accentOnPrimary)
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.subheadline)
                    Text("Add to Diary — \(viewModel.totalCaloriesText)")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                LinearGradient(
                    gradient: Gradient(colors: [AppColors.accent, AppColors.accent.opacity(0.8)]),
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .foregroundColor(AppColors.accentOnPrimary)
            .shadow(color: AppColors.accent.opacity(0.3), radius: 12, y: 6)
        }
        .disabled(viewModel.isLoading || viewModel.selectedItems.isEmpty)
        .opacity((viewModel.isLoading || viewModel.selectedItems.isEmpty) ? 0.6 : 1)
    }
}

private struct ScanResultHeaderText: View {
    var body: some View {
        Label("Ready to add", systemImage: "checkmark.circle.fill")
            .font(.title3.bold())
            .foregroundStyle(AppColors.accent)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScanSummaryStat: View {
    let title: LocalizedStringKey
    let value: String
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.12), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
                    .lineLimit(1)

                Text(value)
                    .font(.subheadline.bold())
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(AppColors.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

private struct ScanCardSurface: ViewModifier {
    let isSelected: Bool
    let showsSelection: Bool

    init(isSelected: Bool = true, showsSelection: Bool = true) {
        self.isSelected = isSelected
        self.showsSelection = showsSelection
    }

    func body(content: Content) -> some View {
        let isHighlighted = showsSelection && isSelected

        content
            .background(
                isHighlighted ? AppColors.accent.opacity(0.04) : AppColors.surface,
                in: RoundedRectangle(cornerRadius: 22)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .stroke(
                        isHighlighted ? AppColors.accent : AppColors.border,
                        lineWidth: 1
                    )
            }
            .shadow(
                color: (isHighlighted ? AppColors.accent : AppColors.textPrimary)
                    .opacity(isHighlighted ? 0.08 : 0.04),
                radius: 10,
                y: 5
            )
            .opacity(showsSelection && !isSelected ? 0.78 : 1)
    }
}

#Preview {
    ScanResultViewPreview()
}

#Preview("Barcode result") {
    ScanResultViewPreview(isBarcodeResult: true)
}

private struct ScanResultViewPreview: View {
    private let isBarcodeResult: Bool
    private let container: AppDependencyContainer
    @State private var coordinator: AppCoordinator

    init(isBarcodeResult: Bool = false) {
        self.isBarcodeResult = isBarcodeResult
        let container = AppDependencyContainer()
        self.container = container
        _coordinator = State(initialValue: AppCoordinator(container: container))
    }

    var body: some View {
        NavigationStack {
        ScanResultView(
            viewModel: ScanResultViewModel(
                items: [
                    .food(FoodAnalysisItem(
                        name: "Chicken breast",
                        category: "Meat",
                        grams: 150,
                        calories: 165,
                        protein: 31,
                        fat: 3.6,
                        carbs: 0,
                        unit: "g",
                        imageUrl: isBarcodeResult
                            ? "https://images.openfoodfacts.org/images/products/301/762/042/2003/front_en.599.400.jpg"
                            : nil,
                        confidence: isBarcodeResult ? nil : 0.95,
                        foodId: nil,
                        barcode: isBarcodeResult ? "3017620422003" : nil,
                        source: isBarcodeResult ? "catalog" : "ai",
                        aiCalories: 165,
                        catalogCalories: nil,
                        catalogCaloriesPer100g: nil,
                        catalogProteinPer100g: nil,
                        catalogFatPer100g: nil,
                        catalogCarbsPer100g: nil
                    )),
                    .food(FoodAnalysisItem(
                        name: "Rice",
                        category: "Grains",
                        grams: 100,
                        calories: 130,
                        protein: 2.7,
                        fat: 0.3,
                        carbs: 28,
                        unit: "g",
                        imageUrl: nil,
                        confidence: 0.9,
                        foodId: nil,
                        barcode: nil,
                        source: "ai",
                        aiCalories: 130,
                        catalogCalories: nil,
                        catalogCaloriesPer100g: nil,
                        catalogProteinPer100g: nil,
                        catalogFatPer100g: nil,
                        catalogCarbsPer100g: nil
                    )),
                    .water(WaterAnalysisItem(amountMl: 250, containers: nil, confidence: 0.95))
                ],
                // Canvas cannot fetch remote API images, so the barcode preview
                // uses a local stand-in while the app loads the product URL.
                imageData: SamplePhoto.data,
                service: MockFoodService(),
                todayFoodVM: TodayFoodViewModel(
                    service: MockFoodService(),
                    coordinator: coordinator
                ),
                waterViewModel: WaterViewModel(
                    coordinator: coordinator,
                    service: MockWaterService()
                ),
                coordinator: nil
            ),
            onFinished: {}
        )
        }
    }
}

private enum SamplePhoto {
    /// Renders a small placeholder "plate of food" JPEG so the preview shows
    /// where the scanned photo appears in the result header.
    static var data: Data? {
        let size = CGSize(width: 400, height: 400)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
            UIColor.white.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 40, y: 40, width: 320, height: 320))
            UIColor.systemGreen.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 100, y: 120, width: 120, height: 120))
            UIColor.brown.setFill()
            ctx.cgContext.fill(CGRect(x: 170, y: 80, width: 70, height: 200))
        }
        return image.jpegData(compressionQuality: 0.85)
    }
}
