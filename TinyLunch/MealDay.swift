import Foundation

/// Saved meals for one local calendar day, newest first.
struct MealDay: Identifiable, Equatable, Sendable {
    /// Year, month and day in the time zone each meal was saved in.
    let id: DateComponents
    let meals: [Meal]

    /// Sum of the known item estimates. Nil when nothing that day could be estimated.
    var knownCalories: Double? {
        let values = meals.compactMap(\.calories)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    var isIncomplete: Bool { meals.contains(where: \.isIncomplete) }

    /// The known total without the "At least" qualifier, for layouts that show the qualifier separately.
    var totalLabel: String {
        guard let knownCalories else { return String(localized: "No estimate") }
        return "\(knownCalories.formatted(.number.precision(.fractionLength(0)))) kcal"
    }

    /// True when the total is a lower bound: some food that day has no estimate.
    var isLowerBound: Bool { isIncomplete && knownCalories != nil }

    var energyLabel: String {
        isLowerBound ? String(localized: "At least \(totalLabel)") : totalLabel
    }

    var spokenEnergy: String {
        guard let knownCalories else { return String(localized: "No estimate") }
        let amount = knownCalories.formatted(.number.precision(.fractionLength(0)))
        return isIncomplete ? String(localized: "At least \(amount) kilocalories") : String(localized: "\(amount) kilocalories")
    }

    static func group(_ meals: [Meal], calendar: Calendar = .current) -> [MealDay] {
        Dictionary(grouping: meals) { $0.localDay(calendar: calendar) }
            .map { MealDay(id: $0.key, meals: $0.value.sorted { $0.savedAt > $1.savedAt }) }
            .sorted { $0.sortKey > $1.sortKey }
    }

    /// "Today", "Yesterday", or the date, relative to `now` in `calendar`.
    func title(now: Date = Date(), calendar: Calendar = .current) -> String {
        if id == Self.day(of: now, calendar: calendar) { return String(localized: "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           id == Self.day(of: yesterday, calendar: calendar) { return String(localized: "Yesterday") }
        var noon = id
        noon.hour = 12
        guard let date = calendar.date(from: noon) else { return "" }
        let sameYear = id.year == calendar.component(.year, from: now)
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        return sameYear
            ? date.formatted(style.weekday(.wide).day().month(.wide))
            : date.formatted(style.day().month(.wide).year())
    }

    static func day(of date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    private var sortKey: Int { (id.year ?? 0) * 10_000 + (id.month ?? 0) * 100 + (id.day ?? 0) }
}

extension Meal {
    /// The time zone the meal was saved in. Nil for meals saved before it was recorded.
    var savedZone: TimeZone? { savedTimeZone.flatMap(TimeZone.init(identifier:)) }

    /// The calendar day the meal was saved on, in the time zone it was saved in.
    /// Meals without a recorded time zone use `calendar`'s time zone.
    func localDay(calendar: Calendar = .current) -> DateComponents {
        var calendar = calendar
        if let savedZone { calendar.timeZone = savedZone }
        return MealDay.day(of: savedAt, calendar: calendar)
    }

    /// Time of day in the time zone the meal was saved in.
    var savedTimeFormat: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.hour().minute()
        if let savedZone { style.timeZone = savedZone }
        return style
    }
}
