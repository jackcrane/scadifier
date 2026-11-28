import SwiftUI

@main
struct ScadifierApp: App {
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
