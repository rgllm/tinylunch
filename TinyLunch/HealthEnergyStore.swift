import Foundation
import HealthKit

enum HealthWriteStatus: Equatable, Sendable {
    case unavailable, notDetermined, denied, authorized
}

/// Write-only access to Apple Health dietary energy. TinyLunch never reads Health data.
protocol DietaryEnergyStore: Sendable {
    func status() -> HealthWriteStatus
    func requestAuthorization() async throws -> HealthWriteStatus
    /// Writes or replaces the sample for `mealID`.
    func save(mealID: UUID, title: String, kcal: Double, date: Date) async throws
    func delete(mealID: UUID) async throws
}

struct HealthKitEnergyStore: DietaryEnergyStore {
    private let store = HKHealthStore()
    private let type = HKQuantityType(.dietaryEnergyConsumed)

    func status() -> HealthWriteStatus {
        guard HKHealthStore.isHealthDataAvailable() else { return .unavailable }
        switch store.authorizationStatus(for: type) {
        case .sharingAuthorized: return .authorized
        case .sharingDenied: return .denied
        default: return .notDetermined
        }
    }

    func requestAuthorization() async throws -> HealthWriteStatus {
        guard HKHealthStore.isHealthDataAvailable() else { return .unavailable }
        try await store.requestAuthorization(toShare: [type], read: [])
        return status()
    }

    func save(mealID: UUID, title: String, kcal: Double, date: Date) async throws {
        // The sync identifier ties the sample to the meal; a higher sync version replaces it after an edit.
        let sample = HKQuantitySample(
            type: type,
            quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
            start: date,
            end: date,
            metadata: [
                HKMetadataKeySyncIdentifier: mealID.uuidString,
                HKMetadataKeySyncVersion: Int(Date().timeIntervalSince1970 * 1000),
                HKMetadataKeyFoodType: title
            ]
        )
        try await store.save(sample)
    }

    func delete(mealID: UUID) async throws {
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier,
            allowedValues: [mealID.uuidString]
        )
        _ = try await store.deleteObjects(of: type, predicate: predicate)
    }
}

/// The optional "Save meals to Apple Health" setting. Off by default.
/// A meal is always saved in TinyLunch first; Health problems never undo that.
@MainActor @Observable
final class HealthSync {
    static let enabledKey = "healthSyncEnabled"
    static let incompleteExplainedKey = "healthIncompleteExplained"

    private let store: any DietaryEnergyStore
    private let defaults: UserDefaults
    private(set) var enabled: Bool
    private(set) var status: HealthWriteStatus
    /// A short explanation after a save or a settings change. Nil when there is nothing to say.
    var message: String?

    init(store: any DietaryEnergyStore = HealthKitEnergyStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.enabledKey)
        status = store.status()
    }

    var isAvailable: Bool { status != .unavailable }

    func setEnabled(_ on: Bool) async {
        message = nil
        if on {
            status = (try? await store.requestAuthorization()) ?? store.status()
            enabled = status == .authorized
            switch status {
            case .authorized, .notDetermined: break
            case .denied: message = Self.accessOffMessage
            case .unavailable: message = String(localized: "Apple Health isn’t available on this device.")
            }
        } else {
            enabled = false
        }
        defaults.set(enabled, forKey: Self.enabledKey)
    }

    func refreshStatus() {
        status = store.status()
    }

    /// Writes the meal's known total, or removes an earlier sample when an edit left the meal incomplete.
    func mealSaved(_ meal: Meal, replacing: Bool) async {
        message = nil
        guard enabled else { return }
        status = store.status()
        guard status == .authorized else {
            message = Self.accessOffMessage
            return
        }
        do {
            guard !meal.isIncomplete, let kcal = meal.calories else {
                if replacing { try await store.delete(mealID: meal.id) }
                if !defaults.bool(forKey: Self.incompleteExplainedKey) {
                    defaults.set(true, forKey: Self.incompleteExplainedKey)
                    message = String(localized: "Incomplete meals aren’t saved to Apple Health, because part of their energy is unknown.")
                }
                return
            }
            try await store.save(mealID: meal.id, title: meal.title, kcal: kcal, date: meal.savedAt)
        } catch {
            message = String(localized: "The meal is saved in TinyLunch, but Apple Health couldn’t be updated.")
        }
    }

    /// Removes the meal's sample. Runs even when the setting is off, so earlier samples don't outlive the meal.
    func mealDeleted(_ id: UUID) async {
        guard store.status() == .authorized else { return }
        try? await store.delete(mealID: id)
    }

    private static var accessOffMessage: String {
        String(localized: "Apple Health access is off. To allow it, open Settings, then Health, Data Access & Devices, TinyLunch.")
    }
}
