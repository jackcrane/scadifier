import SwiftUI

extension Color {
    /// The sidebar's one gray, behind the conversation and its bars alike. Spelled
    /// out, as the system's window background is white from macOS 26.
    static let sidebarGray = ThemeColor(0xEEEEF0, 0x242426).color
}

extension View {
    /// Frosted glass behind a bar that content scrolls under, running on to the
    /// window's edge on that side. Tinted, so that with nothing under it, it is the
    /// same gray as its surroundings.
    func frostedBar(_ edge: Edge.Set) -> some View {
        background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.sidebarGray.opacity(0.72))
                .ignoresSafeArea(edges: edge)
        }
    }

    /// Without the system's own blur at the edges, which would be a second layer of
    /// glass under ours.
    @ViewBuilder func withoutScrollEdgeEffect() -> some View {
        if #available(macOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}
