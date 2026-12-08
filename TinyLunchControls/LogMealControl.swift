import AppIntents
import SwiftUI
import WidgetKit

@main
struct TinyLunchControlsBundle: WidgetBundle {
    var body: some Widget {
        LogMealControl()
    }
}

/// Control Center, Lock Screen and Action button control. It shares no data with the app.
struct LogMealControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.rgllm.tinylunch.log-meal") {
            ControlWidgetButton(action: LogMealIntent()) {
                Label("Log a meal", systemImage: "camera")
            }
        }
        .displayName("Log a meal")
        .description("Opens TinyLunch to the camera.")
    }
}
