import Foundation

final class FoodService: FoodServiceProtocol, Sendable {

    private let client: HTTPClient

    init(client: HTTPClient) {
        self.client = client
    }

    // ── Food Entry ──────────────────────────────────────────────

    func createFoodEntry(
        name: String,
        calories: Double,
        protein: Double?,
        fat: Double?,
        carbs: Double?,
        foodId: String? = nil,
        grams: Double? = nil,
        unit: String? = nil,
        categoryName: String? = nil,
        categoryId: String? = nil,
        createPersonalFood: Bool = false,
        updatePersonalFood: Bool = false,
        imageUrl: String? = nil,
        barcode: String? = nil,
        date: String? = nil
    ) async throws -> FoodEntry {
        let entryDate = date ?? AppDate.dateOnlyFormatter().string(from: Date())
        let request = APIRequest(
            path: FoodEndpoints.createFoodEntry,
            method: .POST,
            body: CreateFoodRequest(
                name: name,
                calories: calories,
                protein: protein,
                fat: fat,
                carbs: carbs,
                foodId: foodId,
                grams: grams,
                unit: unit,
                barcode: barcode,
                categoryName: categoryName,
                categoryId: categoryId,
                createPersonalFood: createPersonalFood,
                updatePersonalFood: updatePersonalFood,
                imageUrl: imageUrl,
                date: entryDate
            )
        )
        return try await client.send(request)
    }

    func getTodayFood() async throws -> [FoodEntry] {
        let endpoint = FoodEndpoints.getTodayFood(date: nil)
        let request = APIRequest<NeverBody>(
            path: endpoint.path,
            method: .GET,
            queryItems: endpoint.query
        )
        return try await client.send(request)
    }

    func getFoodByDate(date: String) async throws -> [FoodEntry] {
        let endpoint = FoodEndpoints.getFoodByDate(date: date)
        let request = APIRequest<NeverBody>(
            path: endpoint.path,
            method: .GET,
            queryItems: endpoint.query
        )
        return try await client.send(request)
    }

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
    ) async throws -> FoodEntry {
        let request = APIRequest(
            path: FoodEndpoints.updateFoodEntry(id: id),
            method: .PATCH,
            body: UpdateFoodEntryRequest(
                name: name,
                calories: calories,
                protein: protein,
                fat: fat,
                carbs: carbs,
                grams: grams,
                unit: unit,
                foodId: foodId,
                date: date,
                imageUrl: imageUrl,
                categoryName: categoryName,
                categoryNameChanged: categoryNameChanged,
                nutritionMode: nutritionMode,
                updatePersonalFood: updatePersonalFood
            )
        )
        return try await client.send(request)
    }

    func deleteFoodEntry(id: String, date: String? = nil) async throws {
        let endpoint = FoodEndpoints.deleteFoodEntry(id: id, date: date)
        let request = APIRequest<NeverBody>(
            path: endpoint.path,
            method: .DELETE,
            queryItems: endpoint.query
        )
        try await client.sendVoid(request)
    }

    // ── Food Catalog ────────────────────────────────────────────

    func searchFood(query: String, limit: Int, offset: Int) async throws -> FoodSearchResponse {
        let endpoint = FoodEndpoints.searchFood(query: query, limit: limit, offset: offset)
        let request = APIRequest<NeverBody>(
            path: endpoint.path,
            method: .GET,
            queryItems: endpoint.query
        )
        return try await client.send(request)
    }

    func getManagerFoods(
        categoryID: String?,
        uncategorized: Bool,
        sort: FoodManagerSort,
        cursor: String?,
        limit: Int
    ) async throws -> FoodManagerCatalogResponse {
        let endpoint = FoodEndpoints.managerFoods(
            categoryID: categoryID,
            uncategorized: uncategorized,
            sort: sort,
            cursor: cursor,
            limit: limit
        )
        let request = APIRequest<NeverBody>(
            path: endpoint.path,
            method: .GET,
            queryItems: endpoint.query
        )
        return try await client.send(request)
    }

    func bulkUpdateFoodCategory(
        foodIds: [String],
        categoryId: String?
    ) async throws -> BulkUpdateFoodCategoryResponse {
        let request = APIRequest(
            path: FoodEndpoints.bulkUpdateFoodCategory,
            method: .PATCH,
            body: BulkUpdateFoodCategoryRequest(
                foodIds: foodIds,
                categoryId: categoryId
            )
        )
        return try await client.send(request)
    }
    
    func selectFood(id: String) async throws {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.selectFood(id),
            method: .POST
        )
        return try await client.sendVoid(request)
    }

    func getPopularFood() async throws -> [CatalogFood] {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.getPopularFood,
            method: .GET
        )
        return try await client.send(request)
    }

    func getFoodById(_ id: String) async throws -> CatalogFood {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.getFoodById(id),
            method: .GET
        )
        return try await client.send(request)
    }

    func getFoodByBarcode(_ barcode: String) async throws -> CatalogFood {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.getFoodByBarcode(barcode),
            method: .GET
        )
        return try await client.send(request)
    }

    func createCatalogFood(_ request: CreateCatalogFoodRequest) async throws -> CatalogFood {
        let apiRequest = APIRequest(
            path: FoodEndpoints.createFood,
            method: .POST,
            body: request
        )
        return try await client.send(apiRequest)
    }

    func updateFood(id: String, request: UpdatePersonalFoodRequest) async throws -> CatalogFood {
        let apiRequest = APIRequest(
            path: FoodEndpoints.updateFood(id: id),
            method: .PATCH,
            body: request
        )
        return try await client.send(apiRequest)
    }

    func deleteFood(id: String) async throws {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.deleteFood(id: id),
            method: .DELETE
        )
        try await client.sendVoid(request)
    }

    func createServing(
        foodID: String,
        name: String,
        grams: Double
    ) async throws -> FoodServing {
        let request = APIRequest(
            path: FoodEndpoints.createServing(foodID: foodID),
            method: .POST,
            body: CreateFoodServingRequest(name: name, grams: grams)
        )
        return try await client.send(request)
    }

    func updateServing(
        foodID: String,
        servingID: String,
        name: String?,
        grams: Double?
    ) async throws -> FoodServing {
        let request = APIRequest(
            path: FoodEndpoints.updateServing(foodID: foodID, servingID: servingID),
            method: .PATCH,
            body: UpdateFoodServingRequest(name: name, grams: grams)
        )
        return try await client.send(request)
    }

    func deleteServing(foodID: String, servingID: String) async throws {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.deleteServing(foodID: foodID, servingID: servingID),
            method: .DELETE
        )
        _ = try await client.send(request) as DeleteFoodServingResponse
    }

    func getPersonalServings() async throws -> [PersonalServingTemplate] {
        try await client.send(APIRequest<NeverBody>(path: FoodEndpoints.personalServings, method: .GET))
    }

    func createPersonalServing(name: String, grams: Double, foodID: String?) async throws -> PersonalServingTemplate {
        try await client.send(APIRequest(path: FoodEndpoints.personalServings, method: .POST, body: CreatePersonalServingRequest(name: name, grams: grams, foodId: foodID)))
    }

    func updatePersonalServing(id: String, name: String?, grams: Double?) async throws -> PersonalServingTemplate {
        try await client.send(APIRequest(path: FoodEndpoints.personalServing(id), method: .PATCH, body: UpdateFoodServingRequest(name: name, grams: grams)))
    }

    func deletePersonalServing(id: String) async throws {
        try await client.sendVoid(APIRequest<NeverBody>(path: FoodEndpoints.personalServing(id), method: .DELETE))
    }

    func linkPersonalServing(id: String, foodID: String) async throws -> PersonalServingTemplate {
        try await client.send(APIRequest(path: FoodEndpoints.personalServingFoods(id), method: .POST, body: PersonalServingFoodLinkRequest(foodId: foodID)))
    }

    func unlinkPersonalServing(id: String, foodID: String) async throws {
        try await client.sendVoid(APIRequest<NeverBody>(path: FoodEndpoints.personalServingFood(servingID: id, foodID: foodID), method: .DELETE))
    }

    func getCategories() async throws -> [FoodCategory] {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.getCategories,
            method: .GET
        )
        return try await client.send(request)
    }

    func createCategory(name: String, icon: String?, color: String?) async throws -> FoodCategory {
        let request = APIRequest(
            path: FoodEndpoints.createCategory,
            method: .POST,
            body: CreateFoodCategoryRequest(name: name, icon: icon, color: color)
        )
        return try await client.send(request)
    }

    func updateCategory(id: String, name: String?, icon: String?, color: String?) async throws -> FoodCategory {
        let request = APIRequest(
            path: FoodEndpoints.updateFoodCategory(id: id),
            method: .PATCH,
            body: UpdateFoodCategoryRequest(name: name, icon: icon, color: color)
        )
        return try await client.send(request)
    }

    func deleteCategory(id: String) async throws {
        let request = APIRequest<NeverBody>(
            path: FoodEndpoints.deleteFoodCategory(id: id),
            method: .DELETE
        )
        try await client.sendVoid(request)
    }

    // ── Upload ──────────────────────────────────────────────────

    func uploadImage(_ data: Data) async throws -> String {
        try await client.sendUpload(
            data: data,
            fileName: "photo.jpg",
            mimeType: "image/jpeg",
            path: FoodEndpoints.uploadFoodImage,
            authenticationRetryPolicy: .never
        )
    }

    // ── Scan ──────────────────────────────────────────────────

    func analyzePhoto(_ data: Data) async throws -> [ScanAnalysisItem] {
        try await client.sendMultipart(
            data: data,
            fileName: "scan.jpg",
            mimeType: "image/jpeg",
            path: FoodEndpoints.analyzeFood,
            authenticationRetryPolicy: .never
        )
    }
}
