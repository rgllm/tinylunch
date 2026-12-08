import Foundation

/// Where an item's kcal per 100 g came from.
enum EnergyBasis: String, Codable, Equatable, Sendable {
    case estimated
    case database
}

struct FoodItem: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var grams: Double?
    var kcalPer100g: Double?
    var preparation: String
    var portionConfirmed = false
    var energyBasis: EnergyBasis = .estimated
    var catalogID: String?
    var catalogVersion: String?
    var alternativeNames: [String] = []
    var identityConfirmed = false

    // Bounds are input sanity checks, not confidence in model accuracy.
    var calories: Double? {
        guard let grams, let kcalPer100g,
              grams.isFinite, grams > 0, grams <= 10_000,
              kcalPer100g.isFinite, kcalPer100g >= 0, kcalPer100g <= 1_000,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return grams * kcalPer100g / 100
    }
}

extension FoodItem: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, grams, kcalPer100g, preparation, portionConfirmed
        case energyBasis, catalogID, catalogVersion, alternativeNames, identityConfirmed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        grams = try container.decodeIfPresent(Double.self, forKey: .grams)
        kcalPer100g = try container.decodeIfPresent(Double.self, forKey: .kcalPer100g)
        preparation = try container.decode(String.self, forKey: .preparation)
        portionConfirmed = try container.decode(Bool.self, forKey: .portionConfirmed)
        // Absent or null stays estimated so archives written before these fields open unchanged.
        energyBasis = try container.decodeIfPresent(EnergyBasis.self, forKey: .energyBasis) ?? .estimated
        catalogID = try container.decodeIfPresent(String.self, forKey: .catalogID)
        catalogVersion = try container.decodeIfPresent(String.self, forKey: .catalogVersion)
        alternativeNames = try container.decodeIfPresent([String].self, forKey: .alternativeNames) ?? []
        identityConfirmed = try container.decodeIfPresent(Bool.self, forKey: .identityConfirmed) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(grams, forKey: .grams)
        try container.encodeIfPresent(kcalPer100g, forKey: .kcalPer100g)
        try container.encode(preparation, forKey: .preparation)
        try container.encode(portionConfirmed, forKey: .portionConfirmed)
        try container.encode(energyBasis, forKey: .energyBasis)
        try container.encode(alternativeNames, forKey: .alternativeNames)
        try container.encode(identityConfirmed, forKey: .identityConfirmed)
        if let catalogID {
            try container.encode(catalogID, forKey: .catalogID)
        } else {
            try container.encodeNil(forKey: .catalogID)
        }
        if let catalogVersion {
            try container.encode(catalogVersion, forKey: .catalogVersion)
        } else {
            try container.encodeNil(forKey: .catalogVersion)
        }
    }
}

struct Meal: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var savedAt = Date()
    /// Time zone identifier at save time, so the meal stays on its local day after travel. Nil in older archives.
    var savedTimeZone: String?
    var items: [FoodItem]
    var estimatorVersion = "apple-on-device-prompt-v1"
    var isIncomplete: Bool { items.isEmpty || items.contains { $0.calories == nil } }
    var calories: Double? {
        let values = items.compactMap(\.calories)
        return values.isEmpty ? nil : values.reduce(0, +)
    }
    var title: String { items.prefix(3).map(\.name).joined(separator: ", ") }
    var calorieLabel: String {
        calories.map { "\($0.formatted(.number.precision(.fractionLength(0)))) kcal" } ?? "No estimate"
    }
}

actor MealStore {
    private struct Archive: Codable {
        /// Schema 1 includes optional per-item energy basis and catalog fields.
        /// Missing keys decode as estimated and nil. Load does not rewrite old files.
        var schemaVersion = 1
        var meals: [Meal]
    }
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("meals.json") }
    init(directory: URL) { self.directory = directory }

    func load() throws -> [Meal] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
        guard archive.schemaVersion == 1 else { throw StoreError.unsupportedVersion }
        return archive.meals.sorted { $0.savedAt > $1.savedAt }
    }

    func save(_ meal: Meal) throws -> [Meal] {
        var meals = try load() // Never overwrite unreadable history.
        guard !meals.contains(where: { $0.id == meal.id }) else { return meals }
        meals.insert(meal, at: 0)
        try write(meals)
        return meals
    }

    /// Replaces a saved meal with the same ID. Fails when the meal is no longer stored.
    func replace(_ meal: Meal) throws -> [Meal] {
        var meals = try load()
        guard let index = meals.firstIndex(where: { $0.id == meal.id }) else { throw StoreError.missingMeal }
        meals[index] = meal
        meals.sort { $0.savedAt > $1.savedAt }
        try write(meals)
        return meals
    }

    func delete(_ id: UUID) throws -> [Meal] {
        let meals = try load().filter { $0.id != id }
        try write(meals)
        return meals
    }

    private func write(_ meals: [Meal]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        var excludedDirectory = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excludedDirectory.setResourceValues(values)
        try JSONEncoder().encode(Archive(meals: meals)).write(to: file, options: [.atomic, .completeFileProtection])
    }

    enum StoreError: Error { case unsupportedVersion, missingMeal }
}

extension FoodItem {
    var showsEstimatedBadge: Bool { energyBasis == .estimated && calories != nil }

    var accessibilityDescription: String {
        var parts = [name]
        parts.append(identityConfirmed ? "Confirmed food" : "Suggested food")
        if !alternativeNames.isEmpty && !identityConfirmed {
            parts.append("Other possible matches: \(alternativeNames.joined(separator: ", "))")
        }
        if showsEstimatedBadge { parts.append("Model estimate") }
        if energyBasis == .database {
            parts.append("USDA catalog estimate")
            if let catalogID { parts.append(catalogID) }
            if let catalogVersion { parts.append(catalogVersion) }
        }
        if let calories {
            let amount = calories.formatted(.number.precision(.fractionLength(0)))
            parts.append("\(amount) kilocalories")
        } else {
            parts.append("Not estimated")
        }
        if let grams {
            let status = portionConfirmed ? "Confirmed portion" : "Suggested portion"
            parts.append("\(grams.formatted()) grams, \(status)")
        }
        if !preparation.isEmpty { parts.append(preparation) }
        return parts.joined(separator: ", ")
    }
}

extension Meal {
    var spokenEnergy: String {
        guard let calories else { return "No estimate" }
        let amount = calories.formatted(.number.precision(.fractionLength(0)))
        return "\(amount) kilocalories"
    }

    var historyAccessibilityLabel: String {
        let context = isIncomplete ? String(localized: "Known foods subtotal") : String(localized: "Estimated meal total")
        var parts = [title, context, spokenEnergy]
        if isIncomplete { parts.append("Incomplete estimate") }
        var style = Date.FormatStyle.dateTime.day().month().hour().minute()
        if let savedZone { style.timeZone = savedZone }
        parts.append(savedAt.formatted(style))
        return parts.joined(separator: ", ")
    }
}
