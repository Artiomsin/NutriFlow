import SwiftUI

struct PersonalServingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: PersonalServingsViewModel
    @State private var selectedServing: PersonalServingTemplate?
    @State private var isCreating = false

    init(viewModel: PersonalServingsViewModel) { _viewModel = State(initialValue: viewModel) }

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.servings.isEmpty {
                    ProgressView()
                } else if viewModel.servings.isEmpty {
                    ContentUnavailableView("No personal portions", systemImage: "scalemass", description: Text("Create a portion, then attach it to the foods where you use it."))
                } else {
                    List(viewModel.servings) { serving in
                        Button { selectedServing = serving } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(serving.name).foregroundStyle(AppColors.textPrimary)
                                Text("\(UnitConversion.formatPortionAmount(grams: serving.grams, unit: "g", preferred: PreferencesStore.shared.preferredUnits)) · \(serving.foods.count) food\(serving.foods.count == 1 ? "" : "s")")
                                    .font(.subheadline).foregroundStyle(AppColors.textSecondary)
                            }
                        }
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
            .sheet(isPresented: $isCreating) { PersonalServingEditorView(viewModel: viewModel) }
            .alert("Couldn’t load portions", isPresented: Binding(get: { viewModel.error != nil }, set: { if !$0 { viewModel.error = nil } })) { Button("Retry") { Task { await viewModel.load() } } } message: { Text("Please try again.") }
        }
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
                    List {
                        Section("Portion") {
                            LabeledContent("Name", value: serving.name)
                            LabeledContent("Amount", value: UnitConversion.formatPortionAmount(grams: serving.grams, unit: "g", preferred: PreferencesStore.shared.preferredUnits))
                        }
                        Section("Used for") {
                            if serving.foods.isEmpty { Text("Not attached to any food yet.").foregroundStyle(.secondary) }
                            ForEach(serving.foods) { food in
                                HStack { Text(food.name); Spacer(); Button("Unlink", role: .destructive) { Task { _ = await viewModel.unlink(servingID: serving.id, foodID: food.id) } } }
                            }
                            Button("Attach food", systemImage: "plus") { isChoosingFood = true }
                        }
                        Section { Button("Delete portion", role: .destructive) { isConfirmingDelete = true } }
                    }
                }
            }
            .navigationTitle("Portion")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: dismiss.callAsFunction) } }
            .confirmationDialog("Delete this portion from all attached foods?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete portion", role: .destructive) { if let serving { Task { if await viewModel.delete(serving) { dismiss() } } } }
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
}

private struct PersonalServingEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: PersonalServingsViewModel
    @State private var name = ""
    @State private var grams = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Amount (g)", text: $grams).keyboardType(.decimalPad)
            }
            .navigationTitle("New Portion")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: dismiss.callAsFunction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Double(grams.replacing(",", with: ".")) == nil)
                }
            }
        }
    }

    private func save() {
        guard let value = Double(grams.replacing(",", with: ".")), value > 0 else { return }
        Task { if await viewModel.create(name: name.trimmingCharacters(in: .whitespacesAndNewlines), grams: value) { dismiss() } }
    }
}
