import SwiftUI

/// One row's piece of the history graph.
struct GitGraphView: View {
    let row: GitGraph.Row
    /// Columns in the whole graph, so that every row is as wide.
    let width: Int
    var height = GitGraphView.rowHeight

    static let rowHeight: CGFloat = 36
    private static let spacing: CGFloat = 12
    /// Columns beyond these are drawn off the edge.
    private static let maximumColumns = 10
    private static let colors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .yellow, .red]

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2
            for segment in row.top {
                draw(segment, from: 0, to: middle, in: &context)
            }
            for segment in row.bottom {
                draw(segment, from: middle, to: size.height, in: &context)
            }
            let center = CGPoint(x: x(row.column), y: middle)
            let dot = Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8))
            context.fill(dot, with: .color(color(row.column)))
            // The current commit's dot is hollow, and so is a merge's.
            let isHead = row.commit.refs.contains { $0 == "HEAD" || $0.hasPrefix("HEAD -> ") }
            if isHead || row.commit.parents.count > 1 {
                let inside = Path(ellipseIn: CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4))
                context.fill(inside, with: .color(EditorTheme.scadifier.background.color))
            }
        }
        .frame(
            width: CGFloat(min(max(width, 1), Self.maximumColumns)) * Self.spacing,
            height: height
        )
        .clipped()
        .accessibilityHidden(true)
    }

    private func x(_ column: Int) -> CGFloat { CGFloat(column) * Self.spacing + Self.spacing / 2 }

    private func color(_ column: Int) -> Color { Self.colors[column % Self.colors.count] }

    private func draw(
        _ segment: GitGraph.Segment,
        from top: CGFloat,
        to bottom: CGFloat,
        in context: inout GraphicsContext
    ) {
        var path = Path()
        let start = CGPoint(x: x(segment.from), y: top)
        let end = CGPoint(x: x(segment.to), y: bottom)
        let half = (top + bottom) / 2
        path.move(to: start)
        path.addCurve(
            to: end,
            control1: CGPoint(x: start.x, y: half),
            control2: CGPoint(x: end.x, y: half)
        )
        context.stroke(path, with: .color(color(segment.color)), lineWidth: 1.5)
    }
}
