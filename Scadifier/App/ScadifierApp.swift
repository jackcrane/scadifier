import SwiftUI

@main
struct ScadifierApp: App {
    init() {
        // Tests run inside the app, and must not touch the Keychain or the server.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            Task { await AccountModel.shared.keepFresh() }
        }
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .appliesAppAppearance()
        }
        .defaultSize(width: 1000, height: 650)
        .commands {
            AppCommands()
        }

        WallThicknessWindow()

        Settings {
            SettingsView()
                .appliesAppAppearance()
        }
    }
}
