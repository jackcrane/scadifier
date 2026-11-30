import SwiftUI

/// Two panes side by side with a divider that can be dragged. Either may be
/// hidden, leaving the other the whole width.
///
/// `HSplitView` is not used: inside `NavigationSplitView` it adds the sidebar's
/// width to its own minimum and runs off both edges of smaller windows.
struct SplitPanes<Leading: View, Trailing: View>: View {
    var minimum: CGFloat = 300
    var showsLeading = true
    var showsTrailing = true
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    /// The leading pane's share of the width.
    @State private var share = 0.5

    var body: some View {
        GeometryReader { available in
            let width = available.size.width - 1
            HStack(spacing: 0) {
                if showsLeading {
                    leading
                        .frame(width: showsTrailing ? clamped(share * width, in: width) : nil)
                }
                if showsLeading, showsTrailing {
                    divider(width: width)
                        .zIndex(1)  // its grab area overlaps both panes
                }
                if showsTrailing {
                    trailing
                        .frame(maxWidth: .infinity)
                }
            }
            .coordinateSpace(.named("panes"))
        }
    }

    private func clamped(_ position: CGFloat, in width: CGFloat) -> CGFloat {
        // Too narrow for both minimums: split what there is.
        guard width >= 2 * minimum else { return max(0, width / 2).rounded() }
        return min(width - minimum, max(minimum, position)).rounded()
    }

    private func divider(width: CGFloat) -> some View {
        Color(nsColor: .separatorColor)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named("panes"))
                            .onChanged { drag in
                                guard width > 0 else { return }
                                share = clamped(drag.location.x, in: width) / width
                            }
                    )
            }
    }
}
