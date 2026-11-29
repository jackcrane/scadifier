import SwiftUI

extension View {
    /// Frosted glass behind a bar that content scrolls under, running on to the
    /// window's edge on that side.
    func frostedBar(_ edge: Edge.Set) -> some View {
        background {
            Rectangle()
                .fill(.thinMaterial)
                .ignoresSafeArea(edges: edge)
        }
    }
}
