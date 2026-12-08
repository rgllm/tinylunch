import AppIntents
import Observation

/// Opens TinyLunch to the camera. Shared with the controls extension; it always runs in the app.
struct LogMealIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a meal"
    static let description = IntentDescription("Opens TinyLunch to the camera so you can photograph a meal.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        LaunchRouter.shared.cameraRequested = true
        return .result()
    }
}

/// A request from outside the app (Siri, Spotlight, a control) waiting for the interface to handle it.
@MainActor @Observable
final class LaunchRouter {
    static let shared = LaunchRouter()
    var cameraRequested = false

    /// Opens the camera only when a photo can be analysed and nothing unsaved would be replaced.
    /// Otherwise the home screen shows the meal in progress or the availability explanation.
    nonisolated static func opensCamera(analysisReady: Bool, hasUnsavedMeal: Bool, sheetShown: Bool) -> Bool {
        analysisReady && !hasUnsavedMeal && !sheetShown
    }
}
