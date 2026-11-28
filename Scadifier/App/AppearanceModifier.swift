import SwiftUI

/// Keeps the application's appearance in sync with the user's preference.
private struct AppearanceModifier: ViewModifier {
    @AppStorage(PreferenceKey.appearance) private var appearance = AppAppearance.system

    func body(content: Content) -> some View {
        content.onChange(of: appearance, initial: true) {
            // `preferredColorScheme(nil)` does not reliably revert to the system
            // appearance on macOS, so set it on the application instead.
            NSApplication.shared.appearance = appearance.nsAppearance
        }
    }
}

extension View {
    func appliesAppAppearance() -> some View {
        modifier(AppearanceModifier())
    }
}
