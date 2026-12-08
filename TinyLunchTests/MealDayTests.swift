import XCTest
@testable import TinyLunch

final class MealDayTests: XCTestCase {
    private let lisbon = TimeZone(identifier: "Europe/Lisbon")!
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private func date(_ text: String, _ zone: TimeZone) -> Date {
        let style = Date.ISO8601FormatStyle(timeZone: zone).year().month().day().time(includingFractionalSeconds: false)
        return try! style.parse(text)
    }

    private func meal(_ kcal: Double?, at date: Date, zone: TimeZone? = nil) -> Meal {
        Meal(savedAt: date, savedTimeZone: zone?.identifier,
             items: [FoodItem(name: "Food", grams: kcal == nil ? nil : 100, kcalPer100g: kcal, preparation: "")])
    }

    func testGroupsByLocalDayNewestFirstWithKnownTotals() {
        let cal = calendar(lisbon)
        let late = meal(500, at: date("2026-12-07T23:50:00", lisbon), zone: lisbon)
        let lunch = meal(700, at: date("2026-12-08T13:00:00", lisbon), zone: lisbon)
        let breakfast = meal(300, at: date("2026-12-08T08:00:00", lisbon), zone: lisbon)
        let days = MealDay.group([lunch, late, breakfast], calendar: cal)

        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].id, DateComponents(year: 2026, month: 12, day: 8))
        XCTAssertEqual(days[0].meals.map(\.id), [lunch.id, breakfast.id])
        XCTAssertEqual(days[0].knownCalories, 1_000)
        XCTAssertFalse(days[0].isIncomplete)
        XCTAssertEqual(days[1].id, DateComponents(year: 2026, month: 12, day: 7))
        XCTAssertEqual(days[1].knownCalories, 500)
    }

    func testIncompleteDayIsAtLeastAndUnknownDayHasNoTotal() {
        let cal = calendar(lisbon)
        let noon = date("2026-12-08T12:00:00", lisbon)
        let mixed = MealDay.group([meal(400, at: noon), meal(nil, at: noon)], calendar: cal)[0]
        XCTAssertEqual(mixed.knownCalories, 400)
        XCTAssertTrue(mixed.isIncomplete)
        XCTAssertTrue(mixed.energyLabel.hasPrefix("At least"))
        XCTAssertTrue(mixed.spokenEnergy.hasPrefix("At least"))

        let unknown = MealDay.group([meal(nil, at: noon)], calendar: cal)[0]
        XCTAssertNil(unknown.knownCalories)
        XCTAssertEqual(unknown.energyLabel, "No estimate")
    }

    func testZeroEnergyIsAKnownTotal() {
        let day = MealDay.group([meal(0, at: Date())])[0]
        XCTAssertEqual(day.knownCalories, 0)
        XCTAssertFalse(day.isIncomplete)
    }

    func testMealSavedAt2350StaysOnItsDayAfterTimeZoneChange() {
        let saved = meal(500, at: date("2026-12-07T23:50:00", lisbon), zone: lisbon)
        // In Tokyo that instant is already 8 Dec; the recorded zone keeps it on 7 Dec.
        XCTAssertEqual(MealDay.group([saved], calendar: calendar(tokyo))[0].id,
                       DateComponents(year: 2026, month: 12, day: 7))
    }

    func testMealsWithoutRecordedZoneUseTheCurrentCalendar() {
        let legacy = meal(500, at: date("2026-12-07T23:50:00", lisbon))
        XCTAssertEqual(MealDay.group([legacy], calendar: calendar(lisbon))[0].id,
                       DateComponents(year: 2026, month: 12, day: 7))
        XCTAssertEqual(MealDay.group([legacy], calendar: calendar(tokyo))[0].id,
                       DateComponents(year: 2026, month: 12, day: 8))
    }

    func testTitlesAreRelativeToNow() {
        let cal = calendar(lisbon)
        let now = date("2026-12-08T00:10:00", lisbon)
        let days = MealDay.group([
            meal(1, at: date("2026-12-08T00:05:00", lisbon), zone: lisbon),
            meal(1, at: date("2026-12-07T23:59:00", lisbon), zone: lisbon),
            meal(1, at: date("2026-12-01T12:00:00", lisbon), zone: lisbon)
        ], calendar: cal)
        XCTAssertEqual(days.map { $0.title(now: now, calendar: cal) }.prefix(2), ["Today", "Yesterday"])
        XCTAssertFalse(days[2].title(now: now, calendar: cal).isEmpty)
        XCTAssertNotEqual(days[2].title(now: now, calendar: cal), "Today")
    }

    func testSavedTimeZoneRoundTripsThroughTheStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let saved = meal(500, at: Date(), zone: tokyo)
        let loaded = try await MealStore(directory: directory).save(saved)
        XCTAssertEqual(loaded.first?.savedTimeZone, "Asia/Tokyo")
    }
}
