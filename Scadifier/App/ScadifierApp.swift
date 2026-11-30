import SwiftUI

@main
struct ScadifierApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // Tests run inside the app, and must not touch the stored login or the server.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            SandboxMigration.run()
            Task { await AccountModel.shared.keepFresh() }
        }
    }

    var body: some Scene {
        // First, so that it is what a launch or a click on the Dock icon brings up.
        WelcomeScene()

        WindowGroup(id: Workspace.windowID) {
            MainView()
                .appliesAppAppearance()
        }
        .defaultSize(width: 1000, height: 650)
        // Only when something is chosen to work on, and not as left at the last quit.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands {
            FileCommands()
            AppCommands()
        }

        WallThicknessWindow()

        Settings {
            SettingsView()
                .appliesAppAppearance()
        }
    }
}
