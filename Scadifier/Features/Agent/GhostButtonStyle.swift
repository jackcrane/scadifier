import SwiftUI

/// A small button with no background of its own until it is pressed.
struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                .primary.opacity(configuration.isPressed ? 0.12 : 0),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(Rectangle())
    }
}
