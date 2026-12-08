import XCTest
@testable import TinyLunch

final class SavedMealEditingTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private let original = Meal(
        savedAt: Date(timeIntervalSince1970: 1_780_000_000),
        savedTimeZone: "Europe/Lisbon",
        items: [FoodItem(name: "Rice", grams: 150, kcalPer100g: 130, preparation: "Cooked", portionConfirmed: true,
                         energyBasis: .database, catalogID: "usda-1", catalogVersion: "v1")],
        estimatorVersion: "apple-on-device-image-v2"
    )

    @MainActor private func model(with meals: [Meal]) async throws -> (AppModel, MealStore, OfflineEstimator) {
        let store = MealStore(directory: directory)
        for meal in meals { _ = try await store.save(meal) }
        let estimator = OfflineEstimator()
        let model = AppModel(estimator: estimator, store: store)
        await model.refresh()
        return (model, store, estimator)
    }

    @MainActor func testLogAgainSavesANewMealAndKeepsTheOriginal() async throws {
        let (model, store, estimator) = try await model(with: [original])
        model.logAgain(original)
        let draft = try XCTUnwrap(model.draft)
        XCTAssertNotEqual(draft.id, original.id)
        XCTAssertFalse(model.isEditingSavedMeal)
        XCTAssertEqual(draft.items.map(\.name), ["Rice"])
        XCTAssertEqual(draft.items.first?.energyBasis, .database)
        XCTAssertNotEqual(draft.items.first?.id, original.items.first?.id)

        await model.save()
        let saved = try await store.load()
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first { $0.id == original.id }, original)
        let copy = try XCTUnwrap(saved.first { $0.id == draft.id })
        XCTAssertGreaterThan(copy.savedAt, original.savedAt)
        XCTAssertEqual(copy.calories, original.calories)
        XCTAssertFalse(model.savedWasEdit)
        let calls = await estimator.calls
        XCTAssertEqual(calls, 0)
    }

    @MainActor func testEditReplacesInPlaceKeepingIDAndDate() async throws {
        let later = Meal(items: [FoodItem(name: "Tea", grams: 200, kcalPer100g: 0, preparation: "")])
        let (model, store, estimator) = try await model(with: [original, later])
        model.edit(original)
        XCTAssertTrue(model.isEditingSavedMeal)
        let item = try XCTUnwrap(model.draft?.items.first)
        model.update(item, correction: .portion(grams: 300), onSuccess: {})
        await model.save()

        let saved = try await store.load()
        XCTAssertEqual(saved.map(\.id), [later.id, original.id])
        let edited = try XCTUnwrap(saved.first { $0.id == original.id })
        XCTAssertEqual(edited.savedAt, original.savedAt)
        XCTAssertEqual(edited.savedTimeZone, "Europe/Lisbon")
        XCTAssertEqual(edited.calories, 390)
        XCTAssertEqual(model.meals, saved)
        XCTAssertTrue(model.savedWasEdit)
        XCTAssertFalse(model.isEditingSavedMeal)
        let calls = await estimator.calls
        XCTAssertEqual(calls, 0)
    }

    @MainActor func testDeletingTheMealBeingEditedDropsTheDraft() async throws {
        let (model, store, _) = try await model(with: [original])
        model.edit(original)
        await model.delete(original)
        XCTAssertNil(model.draft)
        XCTAssertFalse(model.isEditingSavedMeal)
        let saved = try await store.load()
        XCTAssertTrue(saved.isEmpty)
    }

    @MainActor func testStartingAnotherMealEndsTheEdit() async throws {
        let (model, store, _) = try await model(with: [original])
        model.edit(original)
        model.reset()
        model.draft = Meal(items: [FoodItem(name: "Apple", grams: 100, kcalPer100g: 52, preparation: "")])
        await model.save()
        let saved = try await store.load()
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first { $0.id == original.id }, original)
    }

    func testReplaceFailsForAMissingMeal() async throws {
        let store = MealStore(directory: directory)
        do {
            _ = try await store.replace(original)
            XCTFail("Replacing a missing meal must not create it")
        } catch MealStore.StoreError.missingMeal {}
    }

    @MainActor func testMealsFromOlderBuildsCanBeEditedAndLoggedAgain() async throws {
        let legacy = """
        {"schemaVersion":1,"meals":[{"id":"A1B2C3D4-E5F6-4789-A123-456789ABCDEF","savedAt":780000000,"estimatorVersion":"apple-on-device-prompt-v1","items":[{"id":"11111111-2222-4333-8444-555555555555","name":"Rice","grams":150,"kcalPer100g":130,"preparation":"Cooked","portionConfirmed":true}]}]}
        """
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(legacy.utf8).write(to: directory.appendingPathComponent("meals.json"))
        let (model, store, _) = try await model(with: [])
        let old = try XCTUnwrap(model.meals.first)

        model.edit(old)
        await model.save()
        model.logAgain(old)
        await model.save()

        let saved = try await store.load()
        XCTAssertEqual(saved.count, 2)
        let edited = try XCTUnwrap(saved.first { $0.id == old.id })
        XCTAssertEqual(edited.savedAt, old.savedAt)
        XCTAssertNil(edited.savedTimeZone)
        XCTAssertEqual(edited.items.first?.energyBasis, .estimated)
    }
}

/// Apple Intelligence off: any model call would be counted.
private actor OfflineEstimator: FoodEstimating {
    var calls = 0
    func availability() async -> AnalysisAvailabilityState { .appleIntelligenceNotEnabled }
    func analyze(_ image: Data, note: String) async throws -> [FoodItem] { calls += 1; return [] }
    func estimate(name: String, preparation: String) async throws -> FoodItem {
        calls += 1
        throw EstimateError.refused
    }
}
