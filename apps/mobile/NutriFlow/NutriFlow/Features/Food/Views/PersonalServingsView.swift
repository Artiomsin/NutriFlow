import SwiftUI

struct PersonalServingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: PersonalServingsViewModel
    @State private var selectedServing: PersonalServingTemplate?
    @State private var isCreating = false
    @State private var expandedServingIDs: Set<String>

    init(
        viewModel: PersonalServingsViewModel,
        initiallyExpandedServingIDs: Set<String> = []
    ) {
        _viewModel = State(initialValue: viewModel)
        _expandedServingIDs = State(initialValue: initiallyExpandedServingIDs)
    }

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.servings.isEmpty {
                    ScrollView {
                        ServingsListSkeleton()
                            .padding()
                    }
                } else if viewModel.servings.isEmpty {
                    ContentUnavailableView("No personal portions", systemImage: "scalemass", description: Text("Create a portion, then attach it to the foods where you use it."))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            PersonalServingsSummary(count: viewModel.servings.count)

                            ForEach(viewModel.servings) { serving in
                                PersonalServingCard(
                                    serving: serving,
                                    isExpanded: expandedServingIDs.contains(serving.id),
                                    onToggle: { toggle(serving.id) },
                                    onManage: { selectedServing = serving }
                                )
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("My Portions")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done", action: dismiss.callAsFunction) }
                ToolbarItem(placement: .primaryAction) { Button("Add portion", systemImage: "plus") { isCreating = true }.labelStyle(.iconOnly) }
            }
            .task { await viewModel.load() }
            .sheet(item: $selectedServing) { serving in
                PersonalServingDetailView(servingID: serving.id, viewModel: viewModel)
            }
            .sheet(isPresented: $isCreating) {
                PersonalServingEditorView(viewModel: viewModel)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .alert("Couldn’t load portions", isPresented: Binding(get: { viewModel.error != nil }, set: { if !$0 { viewModel.error = nil } })) { Button("Retry") { Task { await viewModel.load() } } } message: { Text("Please try again.") }
        }
    }

    private func toggle(_ servingID: String) {
        withAnimation(.snappy) {
            if expandedServingIDs.contains(servingID) {
                expandedServingIDs.remove(servingID)
            } else {
                expandedServingIDs.insert(servingID)
            }
        }
    }
}

private struct PersonalServingsSummary: View {
    let count: Int

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.title2)
                .foregroundStyle(AppColors.accent)
                .frame(width: 48, height: 48)
                .background(AppColors.accent.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("Reusable portions")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)
                Text("Use one portion across any of your foods.")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
            }

            Spacer(minLength: 0)

            Text("\(count)")
                .font(.title2.bold())
                .foregroundStyle(AppColors.accent)
        }
        .padding()
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct PersonalServingCard: View {
    let serving: PersonalServingTemplate
    let isExpanded: Bool
    let onToggle: () -> Void
    let onManage: () -> Void

    private var amount: String {
        UnitConversion.formatPortionAmount(grams: serving.grams, unit: "g", preferred: PreferencesStore.shared.preferredUnits)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 14) {
                    Image(systemName: "scalemass.fill")
                        .font(.title3)
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 44, height: 44)
                        .background(AppColors.accent.opacity(0.12), in: Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(serving.name)
                            .font(.headline)
                            .foregroundStyle(AppColors.textPrimary)
                        Label(foodCountText, systemImage: "fork.knife")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.textSecondary)
                    }

                    Spacer(minLength: 0)

                    Text(amount)
                        .font(.headline)
                        .foregroundStyle(AppColors.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppColors.accent.opacity(0.12), in: Capsule())

                    Image(systemName: "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(AppColors.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding()

            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()

                    Text("Attached foods")
                        .font(.subheadline.bold())
                        .foregroundStyle(AppColors.textSecondary)

                    if serving.foods.isEmpty {
                        Label("This portion is not attached to a food yet.", systemImage: "fork.knife.circle")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.textSecondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(serving.foods) { food in
                            Label(food.name, systemImage: "fork.knife")
                                .font(.body)
                                .foregroundStyle(AppColors.textPrimary)
                        }
                    }

                    Button("Manage portion", systemImage: "slider.horizontal.3", action: onManage)
                        .font(.subheadline.bold())
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom])
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(AppColors.accent.opacity(isExpanded ? 0.28 : 0.08), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var foodCountText: String {
        let count = serving.foods.count
        return count == 1
            ? AppLocalization.string("1 attached food")
            : AppLocalization.string("\(count) attached foods")
    }
}

private struct PersonalServingDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let servingID: String
    @Bindable var viewModel: PersonalServingsViewModel
    @State private var isChoosingFood = false
    @State private var isConfirmingDelete = false

    private var serving: PersonalServingTemplate? { viewModel.servings.first { $0.id == servingID } }

    var body: some View {
        NavigationStack {
            Group {
                if let serving {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            AppCard {
                                HStack(spacing: 14) {
                                    Image(systemName: "scalemass.fill")
                                        .font(.title2)
                                        .foregroundStyle(AppColors.accent)
                                        .frame(width: 52, height: 52)
                                        .background(AppColors.accent.opacity(0.12), in: Circle())

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(serving.name)
                                            .font(.title3.bold())
                                            .foregroundStyle(AppColors.textPrimary)
                                        Text("Personal portion")
                                            .font(.subheadline)
                                            .foregroundStyle(AppColors.textSecondary)
                                    }

                                    Spacer(minLength: 0)

                                    Text(amount(for: serving))
                                        .font(.headline)
                                        .foregroundStyle(AppColors.accent)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(AppColors.accent.opacity(0.12), in: Capsule())
                                }
                            }

                            AppCard {
                                VStack(alignment: .leading, spacing: 14) {
                                    HStack {
                                        Label("Attached foods", systemImage: "fork.knife")
                                            .font(.headline)
                                            .foregroundStyle(AppColors.textPrimary)

                                        Spacer()

                                        Text("\(serving.foods.count)")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(AppColors.accent)
                                            .frame(minWidth: 30, minHeight: 30)
                                            .background(AppColors.accent.opacity(0.12), in: Circle())
                                    }

                                    Text("This portion will be available when you log any food below.")
                                        .font(.subheadline)
                                        .foregroundStyle(AppColors.textSecondary)

                                    if serving.foods.isEmpty {
                                        ContentUnavailableView(
                                            "No foods attached",
                                            systemImage: "fork.knife.circle",
                                            description: Text("Attach a food to use this portion while logging it.")
                                        )
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                    } else {
                                        VStack(spacing: 10) {
                                            ForEach(serving.foods) { food in
                                                AttachedPersonalServingFoodRow(food: food) {
                                                    Task {
                                                        _ = await viewModel.unlink(
                                                            servingID: serving.id,
                                                            foodID: food.id
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Button("Attach food", systemImage: "plus", action: { isChoosingFood = true })
                                        .font(.subheadline.bold())
                                        .frame(maxWidth: .infinity)
                                        .buttonStyle(.bordered)
                                        .tint(AppColors.accent)
                                }
                            }

                            Button("Delete portion", systemImage: "trash", role: .destructive) {
                                isConfirmingDelete = true
                            }
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.bordered)
                            .tint(AppColors.error)
                        }
                        .padding(20)
                    }
                    .background(AppColors.background.ignoresSafeArea())
                }
            }
            .navigationTitle("Manage Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: dismiss.callAsFunction) } }
            .alert("Delete this portion from all attached foods?", isPresented: $isConfirmingDelete) {
                Button("Delete portion", role: .destructive) {
                    if let serving {
                        Task {
                            if await viewModel.delete(serving) { dismiss() }
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $isChoosingFood) {
                NavigationStack {
                    FoodSearchView(viewModel: viewModel.makeFoodSearchViewModel(), onSelect: { food, _, _ in
                        Task { if await viewModel.link(servingID: servingID, foodID: food.id) { isChoosingFood = false } }
                    })
                }
            }
        }
    }

    private func amount(for serving: PersonalServingTemplate) -> String {
        UnitConversion.formatPortionAmount(
            grams: serving.grams,
            unit: "g",
            preferred: PreferencesStore.shared.preferredUnits
        )
    }
}

private struct AttachedPersonalServingFoodRow: View {
    let food: PersonalServingFood
    let onUnlink: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "fork.knife")
                .font(.subheadline.bold())
                .foregroundStyle(AppColors.accent)
                .frame(width: 40, height: 40)
                .background(AppColors.accent.opacity(0.12), in: Circle())

            Text(food.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button("Remove", role: .destructive, action: onUnlink)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(AppColors.error)
        }
        .padding(12)
        .background(AppColors.surfaceSecondary, in: RoundedRectangle(cornerRadius: AppRadius.medium))
    }
}

private struct PersonalServingEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: PersonalServingsViewModel
    @State private var name = ""
    @State private var grams = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case grams
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    AppCard {
                        HStack(spacing: 12) {
                            Image(systemName: "scalemass.fill")
                                .font(.title3)
                                .foregroundStyle(AppColors.accent)
                                .frame(width: 40, height: 40)
                                .background(AppColors.accent.opacity(0.12), in: .circle)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(amountSummary)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(AppColors.textPrimary)
                                Text("You can attach it to foods after saving.")
                                    .font(.caption)
                                    .foregroundStyle(AppColors.textSecondary)
                            }

                            Spacer(minLength: 0)
                        }
                    }

                    AppCard {
                        VStack(alignment: .leading, spacing: 14) {
                            sectionLabel("Portion", icon: "tag.fill")

                            AppTextField(
                                title: "Name",
                                text: $name,
                                submitLabel: .next,
                                focus: $focusedField,
                                focusValue: .name
                            ) {
                                focusedField = .grams
                            }

                            AppTextField(
                                title: "Amount (g)",
                                text: $grams,
                                keyboardType: .decimalPad,
                                submitLabel: .done,
                                focus: $focusedField,
                                focusValue: .grams
                            ) {
                                focusedField = nil
                            }
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppColors.background)
            .navigationTitle("Add Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: dismiss.callAsFunction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
            // Без автофокуса при появлении: клавиатура поверх анимации шита
            // даёт рывок, а средний детент заставляет шит прыгать в большой.
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (Double(grams.replacing(",", with: ".")) ?? 0) > 0
    }

    private var amountSummary: String {
        guard let grams = Double(grams.replacing(",", with: ".")), grams > 0 else {
            return AppLocalization.string("Enter a portion amount")
        }
        return UnitConversion.formatPortionAmount(grams: grams, unit: "g", preferred: PreferencesStore.shared.preferredUnits)
    }

    private func save() {
        guard let value = Double(grams.replacing(",", with: ".")), value > 0 else { return }
        Task { if await viewModel.create(name: name.trimmingCharacters(in: .whitespacesAndNewlines), grams: value) { dismiss() } }
    }

    private func sectionLabel(_ text: LocalizedStringKey, icon: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: icon)
        }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppColors.textPrimary)
            .symbolRenderingMode(.hierarchical)
            .tint(AppColors.accent)
    }
}

#Preview("Personal portions") {
    let portions = [
        PersonalServingTemplate(
            id: "half-breast",
            name: "Half breast",
            grams: 100,
            createdAt: "",
            foods: [
                PersonalServingFood(id: "chicken", name: "Chicken Breast", imageUrl: nil),
                PersonalServingFood(id: "turkey", name: "Turkey Breast", imageUrl: nil)
            ]
        ),
        PersonalServingTemplate(
            id: "one-cup",
            name: "1 cup",
            grams: 240,
            createdAt: "",
            foods: [
                PersonalServingFood(id: "oatmeal", name: "Oatmeal", imageUrl: nil)
            ]
        ),
        PersonalServingTemplate(
            id: "small-bowl",
            name: "Small bowl",
            grams: 180,
            createdAt: "",
            foods: []
        )
    ]

    PersonalServingsView(
        viewModel: PersonalServingsViewModel(
            service: MockFoodService(),
            coordinator: nil,
            initialServings: portions,
            loadsOnAppear: false
        ),
        initiallyExpandedServingIDs: ["half-breast"]
    )
}

#Preview("Add personal portion") {
    PersonalServingEditorView(
        viewModel: PersonalServingsViewModel(
            service: MockFoodService(),
            coordinator: nil,
            loadsOnAppear: false
        )
    )
}

#Preview("Manage personal portion") {
    let portion = PersonalServingTemplate(
        id: "half-breast",
        name: "Half breast",
        grams: 100,
        createdAt: "",
        foods: [
            PersonalServingFood(id: "chicken", name: "Chicken Breast", imageUrl: nil),
            PersonalServingFood(id: "turkey", name: "Turkey Breast", imageUrl: nil),
            PersonalServingFood(id: "salmon", name: "Grilled Salmon", imageUrl: nil)
        ]
    )

    PersonalServingDetailView(
        servingID: portion.id,
        viewModel: PersonalServingsViewModel(
            service: MockFoodService(),
            coordinator: nil,
            initialServings: [portion],
            loadsOnAppear: false
        )
    )
}
