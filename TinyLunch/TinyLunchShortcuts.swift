import AppIntents

struct TinyLunchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogMealIntent(),
            phrases: [
                "Log a meal in \(.applicationName)",
                "Photograph a meal in \(.applicationName)"
            ],
            shortTitle: "Log a meal",
            systemImageName: "camera"
        )
    }
}
