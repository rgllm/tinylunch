import XCTest
@testable import TinyLunch

final class LogMealIntentTests: XCTestCase {
    @MainActor func testIntentRequestsTheCamera() async throws {
        LaunchRouter.shared.cameraRequested = false
        _ = try await LogMealIntent().perform()
        XCTAssertTrue(LaunchRouter.shared.cameraRequested)
        LaunchRouter.shared.cameraRequested = false
    }

    func testCameraOpensOnlyWhenReadyAndNothingWouldBeLost() {
        XCTAssertTrue(LaunchRouter.opensCamera(analysisReady: true, hasUnsavedMeal: false, sheetShown: false))
        // Unavailable model: the home screen explains why instead.
        XCTAssertFalse(LaunchRouter.opensCamera(analysisReady: false, hasUnsavedMeal: false, sheetShown: false))
        // An unsaved meal stays on screen rather than being replaced by a new photo.
        XCTAssertFalse(LaunchRouter.opensCamera(analysisReady: true, hasUnsavedMeal: true, sheetShown: false))
        XCTAssertFalse(LaunchRouter.opensCamera(analysisReady: true, hasUnsavedMeal: false, sheetShown: true))
    }
}
