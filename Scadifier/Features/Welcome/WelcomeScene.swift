import SwiftUI

/// What the app opens with: somewhere to start from, before any file is open.
struct WelcomeScene: Scene {
    static let id = "welcome"

    var body: some Scene {
        Window("Welcome to Scadifier", id: Self.id) {
            WelcomeView()
                .appliesAppAppearance()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)
    }
}
