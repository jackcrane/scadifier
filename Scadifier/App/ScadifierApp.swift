import SwiftUI

@main
struct ScadifierApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // Tests run inside the app, and must not touch the stored login or the server.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            Task { await AccountModel.shared.keepFresh() }
        }
    }

    var body: some Scene {
        WindowGroup(id: Workspace.windowID) {
            MainView()
                .appliesAppAppearance()
        }
        .defaultSize(width: 1000, height: 650)
        // The shorter title bar, with less room above the tabs.
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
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
