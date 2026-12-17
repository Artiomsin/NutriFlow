import Foundation

protocol FoodServiceProtocol: Sendable {

    // ── Food Entry ──────────────────────────────────────────────

    @discardableResult
    func createFoodEntry(
        name: String,
        calories: Double,
        protein: Double?,
        fat: Double?,
        carbs: Double?,
        foodId: String?,
        grams: Double?,
        unit: String?,
        categoryName: String?,
        categoryId: String?,
        createPersonalFood: Bool,
        updatePersonalFood: Bool,
        imageUrl: String?,
        barcode: String?,
        date: String?
    ) async throws -> FoodEntry

    func getTodayFood() async throws -> [FoodEntry]

    func getFoodByDate(date: String) async throws -> [FoodEntry]

    @discardableResult
    func updateFoodEntry(
        id: String,
        name: String?,
        calories: Double?,
        protein: Double?,
        fat: Double?,
        carbs: Double?,
        grams: Double?,
        unit: String?,
        foodId: String?,
        date: String?,
        imageUrl: String?,
        categoryName: String?,
        categoryNameChanged: Bool,
        nutritionMode: FoodNutritionMode?,
        updatePersonalFood: Bool?
    ) async throws -> FoodEntry

    func deleteFoodEntry(
        id: String,
        date: String?
    ) async throws

    // ── Food Catalog ────────────────────────────────────────────

    func searchFood(query: String, limit: Int, offset: Int) async throws -> FoodSearchResponse

    func getManagerFoods(
        categoryID: String?,
        uncategorized: Bool,
        sort: FoodManagerSort,
        cursor: String?,
        limit: Int
    ) async throws -> FoodManagerCatalogResponse

    func bulkUpdateFoodCategory(
        foodIds: [String],
        categoryId: String?
    ) async throws -> BulkUpdateFoodCategoryResponse
    
    func selectFood(id: String) async throws
    
    func getPopularFood() async throws -> [CatalogFood]

    func getFoodById(_ id: String) async throws -> CatalogFood

    func getFoodByBarcode(_ barcode: String) async throws -> CatalogFood

    func createCatalogFood(_ request: CreateCatalogFoodRequest) async throws -> CatalogFood

    @discardableResult
    func updateFood(id: String, request: UpdatePersonalFoodRequest) async throws -> CatalogFood

    func deleteFood(id: String) async throws

    func createServing(
        foodID: String,
        name: String,
        grams: Double
    ) async throws -> FoodServing

    func updateServing(
        foodID: String,
        servingID: String,
        name: String?,
        grams: Double?
    ) async throws -> FoodServing

    func deleteServing(foodID: String, servingID: String) async throws

    func getPersonalServings() async throws -> [PersonalServingTemplate]
    func createPersonalServing(name: String, grams: Double, foodID: String?) async throws -> PersonalServingTemplate
    func updatePersonalServing(id: String, name: String?, grams: Double?) async throws -> PersonalServingTemplate
    func deletePersonalServing(id: String) async throws
    func linkPersonalServing(id: String, foodID: String) async throws -> PersonalServingTemplate
    func unlinkPersonalServing(id: String, foodID: String) async throws

    func getCategories() async throws -> [FoodCategory]

    func createCategory(name: String, icon: String?, color: String?) async throws -> FoodCategory

    func updateCategory(id: String, name: String?, icon: String?, color: String?) async throws -> FoodCategory

    func deleteCategory(id: String) async throws

    // ── Upload ──────────────────────────────────────────────────

    func uploadImage(_ data: Data) async throws -> String

    // ── Scan ──────────────────────────────────────────────────

    func analyzePhoto(_ data: Data) async throws -> [ScanAnalysisItem]
}
