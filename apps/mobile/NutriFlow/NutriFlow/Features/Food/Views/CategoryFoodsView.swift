import SwiftUI

struct CategoryFoodsView: View {
    let category: FoodCategory?
    let availableCategories: [FoodCategory]
    let onCategoriesChanged: () async -> Void
    
    @State private var categorySearchText = ""
    @State private var viewModel: CategoryFoodsViewModel
    @State private var selectedFoodIDs = Set<String>()
    @State private var isSelecting = false
    @State private var isChoosingDestination = false
    @State private var foodToEdit: CatalogFood?
    @State private var selectedFilter: FoodCatalogFilter = .all
    @State private var sortOption: FoodSortOption = .recentlyAdded

    init(
        category: FoodCategory,
        availableCategories: [FoodCategory],
        viewModel: CategoryFoodsViewModel,
        onCategoriesChanged: @escaping () async -> Void
    ) {
        self.category = category
        self.availableCategories = availableCategories
        self.onCategoriesChanged = onCategoriesChanged
        _viewModel = State(initialValue: viewModel)
    }

    init(
        availableCategories: [FoodCategory],
        viewModel: CategoryFoodsViewModel,
        onCategoriesChanged: @escaping () async -> Void
    ) {
        self.category = nil
        self.availableCategories = availableCategories
        self.onCategoriesChanged = onCategoriesChanged
        _viewModel = State(initialValue: viewModel)
    }

    private var selectedCount: Int {
        selectedFoodIDs.count
    }

    // Categories are reloaded after a move. Resolve the current value by ID so
    // the header and counters never keep showing the snapshot from sheet launch.
    private var displayedCategory: FoodCategory? {
        guard let category else { return nil }
        return availableCategories.first { $0.id == category.id } ?? category
    }
    
    private var isSystemCategory: Bool {
        displayedCategory.map { !$0.isPersonal } ?? false
    }

    private var categoryAccentColor: Color {
        guard let category = displayedCategory else { return AppColors.accent }
        return Color(hex: category.color ?? "#1A7F37") ?? AppColors.accent
    }

    private var personalFoods: [CatalogFood] {
        viewModel.foods.filter { $0.source == "user" }
    }

    private var systemFoods: [CatalogFood] {
        viewModel.foods.filter { $0.source != "user" }
    }

    private var managerFilters: [(filter: FoodCatalogFilter, title: String, count: Int, color: Color)] {
        let facets = viewModel.managerFacets
        let categoryCounts = Dictionary(
            uniqueKeysWithValues: (facets?.categories ?? []).map { ($0.id, $0.count) }
        )
        let baseFilters: [(FoodCatalogFilter, String, Int, Color)] = [
            (.all, String(localized: "food_manager.all"), facets?.total ?? viewModel.foods.count, AppColors.accent),
            (.uncategorized, String(localized: "food_manager.uncategorized"), facets?.uncategorized ?? viewModel.foods.filter { $0.categoryId == nil }.count, AppColors.textSecondary)
        ]

        let categoryFilters = availableCategories.map { category in
            (
                FoodCatalogFilter.category(category.id),
                category.name,
                categoryCounts[category.id] ?? 0,
                Color(hex: category.color ?? "#1A7F37") ?? AppColors.accent
            )
        }

        return (baseFilters + categoryFilters).map { filter, title, count, color in
            (filter: filter, title: title, count: count, color: color)
        }
    }

    private var filteredManagerFoods: [CatalogFood] {
        viewModel.foods
    }

    private var categoriesByID: [String: FoodCategory] {
        Dictionary(uniqueKeysWithValues: availableCategories.map { ($0.id, $0) })
    }

    private var personalFoodGroups: [PersonalFoodCategoryGroup] {
        guard category == nil else { return [] }

        let personalCategoryIDs = Set(
            availableCategories.filter(\.isPersonal).map(\.id)
        )
        let systemCategoryIDs = Set(
            availableCategories.filter { !$0.isPersonal }.map(\.id)
        )

        let uncategorizedFoods = personalFoods.filter { $0.categoryId == nil }
        let foodsInPersonalCategories = personalFoods.filter {
            guard let categoryID = $0.categoryId else { return false }
            return personalCategoryIDs.contains(categoryID)
        }
        let foodsInSystemCategories = personalFoods.filter {
            guard let categoryID = $0.categoryId else { return false }
            // Foods whose category is no longer available stay visible here
            // instead of disappearing from the manager.
            return systemCategoryIDs.contains(categoryID) ||
                (!personalCategoryIDs.contains(categoryID) && !systemCategoryIDs.contains(categoryID))
        }

        return [
            PersonalFoodCategoryGroup(
                id: "uncategorized",
                title: "Uncategorized",
                icon: "folder.badge.minus",
                color: AppColors.accent,
                foods: uncategorizedFoods
            ),
            PersonalFoodCategoryGroup(
                id: "personal-categories",
                title: "Personal Categories",
                icon: "person.fill",
                color: AppColors.accent,
                foods: foodsInPersonalCategories
            ),
            PersonalFoodCategoryGroup(
                id: "system-categories",
                title: "System Categories",
                icon: "globe",
                color: AppColors.textSecondary,
                foods: foodsInSystemCategories
            )
        ]
        .filter { !$0.foods.isEmpty }
    }

    private var destinationCategories: [FoodCategory] {
        guard let category else { return availableCategories }
        return availableCategories.filter { $0.id != category.id }
    }

    @ViewBuilder
    private func categoryHeader(_ category: FoodCategory) -> some View {
        let categoryColor: Color = Color(hex: category.color ?? "#1A7F37") ?? AppColors.accent

        HStack(spacing: 16) {
            // Category icon — large circle on left
            CategoryIconView(
                iconName: category.icon ?? FoodCategoryIcons.defaultIcon,
                color: categoryColor
            )
            .frame(width: 48, height: 48)
            .background(categoryColor.opacity(0.12))
            .clipShape(.circle)

            // Name + count (center)
            VStack(alignment: .leading, spacing: 5) {
                Text(category.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Image(systemName: "cart.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(categoryColor)

                    Text("\(category.foodCount) foods")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppColors.textSecondary)
                }
            }

            Spacer(minLength: 0)

            // Right badge — compact food count pill
            VStack(alignment: .center, spacing: 3) {
                Text("\(category.foodCount)")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(categoryColor)
                    .minimumScaleFactor(0.6)

                Text("foods")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(categoryColor.opacity(0.6))
            }
            .frame(width: 48)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(categoryColor.opacity(0.06), in: .rect(cornerRadius: AppRadius.large))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .stroke(categoryColor, lineWidth: 1.5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surface, in: .rect(cornerRadius: AppRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(categoryColor, lineWidth: 2)
        }
        .shadow(color: categoryColor.opacity(0.08), radius: 6, x: 0, y: 2)
    }

    @ViewBuilder
    private var manageAllHeader: some View {
        HStack(spacing: 16) {
            // Category icon — large circle on left
            Image(systemName: "tag.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(AppColors.accent)
                .frame(width: 48, height: 48)
                .background(AppColors.accent.opacity(0.12))
                .clipShape(.circle)

            // Name + subtitle (center)
            VStack(alignment: .leading, spacing: 5) {
                Text("Manage Dishes")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)

                Text("Select your foods to assign or remove a category.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColors.textSecondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surface, in: .rect(cornerRadius: AppRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.accent, lineWidth: 2)
        }
        .shadow(color: AppColors.accent.opacity(0.08), radius: 6, x: 0, y: 2)
    }


    private var managerResultsHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("food_manager.your_dishes")
                    .font(.headline)
                    .foregroundStyle(AppColors.textPrimary)

                HStack(spacing: 4) {
                    Text(filteredManagerFoods.count, format: .number)
                    Text("food_manager.results")
                }
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
            }

            Spacer(minLength: 12)

            Menu {
                Picker("food_manager.sort_picker", selection: $sortOption) {
                    ForEach(FoodSortOption.allCases, id: \.self) { option in
                        Text(option.title)
                            .tag(option)
                    }
                }
            } label: {
                Label("food_manager.sort", systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(AppColors.accent)
            .accessibilityHint("food_manager.sort_hint")
        }
        .textCase(nil)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    var body: some View {
        List {
            Section {
                if let category = displayedCategory {
                    categoryHeader(category)
                } else {
                    VStack(spacing: 20) {
                        ManageDishesSummaryCard(
                            totalCount: viewModel.managerFacets?.total ?? viewModel.foods.count,
                            personalCount: viewModel.managerFacets?.personal ?? personalFoods.count,
                            systemCount: viewModel.managerFacets?.system ?? systemFoods.count
                        )

                        FoodCategoryFilterBar(
                            filters: managerFilters,
                            selection: $selectedFilter
                        )
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            switch viewModel.state {
            case .idle, .loading:
                skeletonRows()

            case .error(let error):
                ErrorView(error: error) {
                    Task { await viewModel.load() }
                }

            case .loaded:
                if viewModel.foods.isEmpty {
                    ContentUnavailableView(
                        "No foods",
                        systemImage: "tray",
                        description: Text("Foods assigned to this category will appear here.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if isSystemCategory {
                    if !personalFoods.isEmpty {
                        Section("Personal") {
                            ForEach(personalFoods) { food in
                                foodRow(food)
                                    .task {
                                        await viewModel.loadMoreIfNeeded(current: food)
                                    }
                            }
                        }
                    }

                    Section("System") {
                        if systemFoods.isEmpty {
                            Text("No system foods in this category.")
                                .foregroundStyle(AppColors.textSecondary)
                        } else {
                            ForEach(systemFoods) { food in
                                systemFoodRow(food)
                                    .task {
                                        await viewModel.loadMoreIfNeeded(current: food)
                                    }
                            }
                        }
                    }

                    if viewModel.isLoadingMore {
                        skeletonRows(count: 2)
                    }

                } else if category == nil {
                    Section {
                        managerResultsHeader
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)

                        if filteredManagerFoods.isEmpty {
                            ContentUnavailableView(
                                "food_manager.empty_title",
                                systemImage: "fork.knife",
                                description: Text("food_manager.empty_description")
                            )
                            .frame(maxWidth: .infinity, minHeight: 220)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        } else {
                            ForEach(filteredManagerFoods) { food in
                                managerFoodRow(food)
                                    .task {
                                        guard food.id == filteredManagerFoods.last?.id else { return }
                                        await viewModel.loadMore()
                                    }
                            }
                        }
                    }

                    if viewModel.isLoadingMore {
                        skeletonRows(count: 2)
                    }
                } else {
                    ForEach(viewModel.foods) { food in
                        foodRow(food)
                            .task {
                                await viewModel.loadMoreIfNeeded(current: food)
                            }
                    }

                    if viewModel.isLoadingMore {
                        skeletonRows(count: 2)
                    }
                }
            }
        }
        .listStyle(.plain)
        .animation(.easeOut(duration: 0.25), value: viewModel.state)
        .animation(.easeOut(duration: 0.2), value: viewModel.isLoadingMore)
        .listRowSpacing(16)
        .listSectionSpacing(16)
        .scrollContentBackground(.hidden)
        .background(AppColors.background)
        .navigationTitle(displayedCategory.map { Text($0.name) } ?? Text("Manage Foods"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button("Cancel") {
                        selectedFoodIDs.removeAll()
                        isSelecting = false
                    }
                    .tint(categoryAccentColor)
                }
            }

            if isSelecting, selectedCount > 0 {
                ToolbarItem(placement: .bottomBar) {
                    Button("Change Category") {
                        isChoosingDestination = true
                    }
                    .disabled(viewModel.isUpdating)
                    .tint(categoryAccentColor)
                }
            }
        }
        .navigationDestination(isPresented: $isChoosingDestination) {
            List {
                Section {
                    Button(role: .destructive) {
                        updateCategories(to: nil)
                    } label: {
                        Label("Unassign Category", systemImage: "folder.badge.minus")
                    }
                }

                let filteredCategories = destinationCategories.filter {
                    categorySearchText.isEmpty ||
                    $0.name.localizedCaseInsensitiveContains(categorySearchText)
                }

                if !filteredCategories.filter(\.isPersonal).isEmpty {
                    Section("My Categories") {
                        ForEach(filteredCategories.filter(\.isPersonal)) { destination in
                            categoryRow(destination)
                        }
                    }
                }

                if !filteredCategories.filter({ !$0.isPersonal }).isEmpty {
                    Section("System Categories") {
                        ForEach(filteredCategories.filter { !$0.isPersonal }) { destination in
                            categoryRow(destination)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(
                text: $categorySearchText,
                prompt: "Search categories"
            )
            .navigationTitle("Choose Category")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear {
                categorySearchText = ""
            }
        }
        .sheet(item: $foodToEdit) { food in
            EditPersonalFoodView(
                viewModel: viewModel.makeEditPersonalFoodViewModel(for: food)
            ) {
                await viewModel.load()
                await onCategoriesChanged()
            }
        }
        .task {
            await reloadManagerFoods()
        }
        .onChange(of: selectedFilter) { _, _ in
            Task { await reloadManagerFoods() }
        }
        .onChange(of: sortOption) { _, _ in
            Task { await reloadManagerFoods() }
        }
    }

    private func systemFoodRow(_ food: CatalogFood) -> some View {
        CategoryFoodCard(
            food: food,
            isSelecting: false,
            isSelected: false,
            accentColor: categoryAccentColor
        )
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }

    private func managerFoodRow(_ food: CatalogFood) -> some View {
        foodRow(food)
    }

    @ViewBuilder
    private func foodRow(_ food: CatalogFood) -> some View {
        let canEdit = food.source == "user"

        ZStack(alignment: .topTrailing) {
            Button {
                toggleSelection(food)
            } label: {
                CategoryFoodCard(
                    food: food,
                    isSelecting: isSelecting,
                    isSelected: selectedFoodIDs.contains(food.id),
                    accentColor: categoryAccentColor,
                    reservesEditSpace: canEdit && !isSelecting
                )
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)

            if canEdit && !isSelecting {
                Button {
                    foodToEdit = food
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.accent)
                        .labelStyle(.iconOnly)
                        .frame(width: 32, height: 32)
                        .background(AppColors.background, in: Circle())
                        .overlay {
                            Circle()
                                .stroke(AppColors.border, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(food.name)")
                .padding(10)
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityHint(canEdit
            ? "Select this food to change its category."
            : "System foods can’t be moved.")
    }
    
    private func toggleSelection(_ food: CatalogFood) {
        guard food.source == "user" else { return }

        if selectedFoodIDs.contains(food.id) {
            selectedFoodIDs.remove(food.id)
        } else {
            selectedFoodIDs.insert(food.id)
        }

        isSelecting = !selectedFoodIDs.isEmpty
    }

    private func reloadManagerFoods() async {
        guard category == nil else {
            await viewModel.load()
            return
        }

        let request: (categoryID: String?, uncategorized: Bool) = switch selectedFilter {
        case .all:
            (nil, false)
        case .uncategorized:
            (nil, true)
        case .category(let categoryID):
            (categoryID, false)
        }

        await viewModel.loadManager(
            categoryID: request.categoryID,
            uncategorized: request.uncategorized,
            sort: sortOption.managerSort
        )
    }

    private func categoryRow(_ destination: FoodCategory) -> some View {
        let categoryColor: Color = Color(hex: destination.color ?? "#1A7F37") ?? AppColors.accent

        return Button {
            updateCategories(to: destination.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: destination.icon ?? "tag.fill")
                    .foregroundStyle(categoryColor)
                    .frame(width: 32, height: 32)
                    .background(categoryColor.opacity(0.12), in: .circle)

                Text(destination.name)
                    .foregroundStyle(.primary)

                Spacer()
            }
            .padding(10)
            .background(categoryColor.opacity(0.06), in: .rect(cornerRadius: AppRadius.small))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.small)
                    .stroke(categoryColor.opacity(0.25), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func skeletonRows(count: Int = 6) -> some View {
        ForEach(0..<count, id: \.self) { _ in
            CategoryFoodSkeletonRow(showsSelection: isSelecting)
            .transition(.opacity)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private func updateCategories(to categoryId: String?) {
        let foodIDs = selectedFoodIDs

        Task {
            guard await viewModel.assignSelectedFoods(foodIDs, to: categoryId) else {
                return
            }

            selectedFoodIDs.removeAll()
            isSelecting = false
            await onCategoriesChanged()
            isChoosingDestination = false
        }
    }
}
private struct PersonalFoodCategoryGroup: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
    let foods: [CatalogFood]
}

private struct PersonalFoodCategorySection: View {
    let group: PersonalFoodCategoryGroup
    let categoriesByID: [String: FoodCategory]
    let isSelecting: Bool
    let selectedFoodIDs: Set<String>
    let loadsMoreWhenVisible: Bool
    let onToggleSelection: (CatalogFood) -> Void
    let onEdit: (CatalogFood) -> Void
    let onReachEnd: () -> Void

    var body: some View {
        Section {
            ForEach(group.foods) { food in
                ZStack(alignment: .topTrailing) {
                    Button {
                        onToggleSelection(food)
                    } label: {
                        let category = food.categoryId.flatMap { categoriesByID[$0] }
                        let categoryColor = category.flatMap {
                            Color(hex: $0.color ?? "#1A7F37")
                        } ?? group.color

                        CategoryFoodCard(
                            food: food,
                            isSelecting: isSelecting,
                            isSelected: selectedFoodIDs.contains(food.id),
                            accentColor: categoryColor,
                            showsCategory: true,
                            categoryDisplayName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: categoryColor,
                            reservesEditSpace: !isSelecting
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)

                    // The pencil is a sibling of the selection button, so it
                    // stays independently tappable while appearing inside the card.
                    if !isSelecting {
                        Button {
                            onEdit(food)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.accent)
                                .labelStyle(.iconOnly)
                                .frame(width: 32, height: 32)
                                .background(AppColors.background, in: Circle())
                                .overlay {
                                    Circle()
                                        .stroke(AppColors.border, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit \(food.name)")
                        .padding(10)
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityHint("Select this food to change its category.")
                .task {
                    guard loadsMoreWhenVisible, food.id == group.foods.last?.id else {
                        return
                    }
                    onReachEnd()
                }
            }
        } header: {
            Label(group.title, systemImage: group.icon)
                .foregroundStyle(group.color)
        }
    }
}

