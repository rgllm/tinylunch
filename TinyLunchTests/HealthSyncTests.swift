import XCTest
@testable import TinyLunch

final class HealthSyncTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suite = "HealthSyncTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private let rice = FoodItem(name: "Rice", grams: 150, kcalPer100g: 130, preparation: "Cooked")
    private let sauce = FoodItem(name: "Sauce", grams: nil, kcalPer100g: nil, preparation: "")

    @MainActor private func makeModel(_ health: FakeEnergyStore) async -> (AppModel, HealthSync) {
        let sync = HealthSync(store: health, defaults: defaults)
        let model = AppModel(estimator: NoModelEstimator(), store: MealStore(directory: directory), health: sync)
        await model.refresh()
        return (model, sync)
    }

    @MainActor func testOffByDefaultAndPermissionOnlyWhenTurnedOn() async {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        XCTAssertFalse(sync.enabled)
        model.draft = Meal(items: [rice])
        await model.save()
        XCTAssertEqual(health.requests, 0)
        XCTAssertTrue(health.samples.isEmpty)

        await sync.setEnabled(true)
        XCTAssertEqual(health.requests, 1)
        XCTAssertTrue(sync.enabled)
        XCTAssertTrue(defaults.bool(forKey: HealthSync.enabledKey))
    }

    @MainActor func testSaveEditAndDeleteKeepHealthInSync() async throws {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)

        model.draft = Meal(items: [rice])
        await model.save()
        let saved = try XCTUnwrap(model.savedMeal)
        XCTAssertEqual(health.samples[saved.id]?.kcal, 195)
        XCTAssertEqual(health.samples[saved.id]?.date, saved.savedAt)

        model.edit(saved)
        let item = try XCTUnwrap(model.draft?.items.first)
        model.update(item, correction: .portion(grams: 300), onSuccess: {})
        await model.save()
        XCTAssertEqual(health.samples.count, 1)
        XCTAssertEqual(health.samples[saved.id]?.kcal, 390)

        await model.delete(saved)
        XCTAssertTrue(health.samples.isEmpty)
    }

    @MainActor func testIncompleteMealsAreSkippedAndExplainedOnce() async throws {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)

        model.draft = Meal(items: [rice, sauce])
        await model.save()
        XCTAssertTrue(health.samples.isEmpty)
        XCTAssertNotNil(sync.message)

        model.draft = Meal(items: [sauce])
        await model.save()
        XCTAssertNil(sync.message, "The explanation is shown once")
    }

    @MainActor func testEditThatMakesAMealIncompleteRemovesItsSample() async throws {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)
        model.draft = Meal(items: [rice])
        await model.save()
        let saved = try XCTUnwrap(model.savedMeal)

        model.edit(saved)
        model.draft?.items.append(sauce)
        await model.save()
        XCTAssertNil(health.samples[saved.id])
    }

    @MainActor func testDeniedOrRevokedAccessKeepsTheAppWorking() async throws {
        let health = FakeEnergyStore()
        health.grant = .denied
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)
        XCTAssertFalse(sync.enabled)
        XCTAssertNotNil(sync.message)

        health.grant = .authorized
        await sync.setEnabled(true)
        XCTAssertTrue(sync.enabled)
        health.current = .denied // Revoked in Settings.
        model.draft = Meal(items: [rice])
        await model.save()
        XCTAssertEqual(model.meals.count, 1, "The meal is still saved in TinyLunch")
        XCTAssertNil(model.issue)
        XCTAssertNotNil(sync.message)
        XCTAssertTrue(health.samples.isEmpty)
    }

    @MainActor func testHealthFailureDoesNotFailTheSave() async throws {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)
        health.failWrites = true
        model.draft = Meal(items: [rice])
        await model.save()
        XCTAssertEqual(model.meals.count, 1)
        XCTAssertTrue(model.savedNotice)
        XCTAssertNil(model.issue)
        XCTAssertNotNil(sync.message)
    }

    @MainActor func testDeleteRemovesSamplesEvenAfterTurningSyncOff() async throws {
        let health = FakeEnergyStore()
        let (model, sync) = await makeModel(health)
        await sync.setEnabled(true)
        model.draft = Meal(items: [rice])
        await model.save()
        let saved = try XCTUnwrap(model.savedMeal)
        await sync.setEnabled(false)
        await model.delete(saved)
        XCTAssertTrue(health.samples.isEmpty)
    }
}

private final class FakeEnergyStore: DietaryEnergyStore, @unchecked Sendable {
    struct Sample { var kcal: Double; var date: Date }
    var grant = HealthWriteStatus.authorized
    var current = HealthWriteStatus.notDetermined
    var requests = 0
    var failWrites = false
    var samples: [UUID: Sample] = [:]

    func status() -> HealthWriteStatus { current }
    func requestAuthorization() async throws -> HealthWriteStatus {
        requests += 1
        current = grant
        return current
    }
    func save(mealID: UUID, title: String, kcal: Double, date: Date) async throws {
        if failWrites { throw CocoaError(.featureUnsupported) }
        samples[mealID] = Sample(kcal: kcal, date: date)
    }
    func delete(mealID: UUID) async throws {
        samples[mealID] = nil
    }
}

private actor NoModelEstimator: FoodEstimating {
    func availability() async -> AnalysisAvailabilityState { .appleIntelligenceNotEnabled }
    func analyze(_ image: Data, note: String) async throws -> [FoodItem] { [] }
    func estimate(name: String, preparation: String) async throws -> FoodItem { throw EstimateError.refused }
}
