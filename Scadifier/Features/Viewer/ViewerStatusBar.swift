import SwiftUI

/// Matches the editor's status bar. Click it to read what the render printed.
struct ViewerStatusBar: View {
    let viewer: ViewerModel
    private let theme = EditorTheme.scadifier
    @State private var showsMessages = false

    var body: some View {
        HStack(spacing: 12) {
            stateLabel
            if !viewer.model.messages.isEmpty {
                Button {
                    showsMessages.toggle()
                } label: {
                    Label("\(viewer.model.messages.count)", systemImage: "text.bubble")
                }
                .buttonStyle(.plain)
                .help("Compiler output")
                .popover(isPresented: $showsMessages) { messages }
            }
            Spacer(minLength: 8)
            // An error needs the room more than the old model's figures do.
            if !viewer.model.mesh.isEmpty, !hasFailed {
                // Narrow panes drop the least useful figures instead of cutting one off.
                ViewThatFits(in: .horizontal) {
                    ForEach([3, 2, 1], id: \.self) { count in
                        Text(figures.prefix(count).joined(separator: "  ·  "))
                            .fixedSize()
                    }
                }
                .monospacedDigit()
                .help(figures.joined(separator: "\n"))
                .layoutPriority(-1)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.secondaryText.color)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(theme.gutterBackground.color)
        .overlay(alignment: .top) {
            theme.separator.color.frame(height: 1)
        }
    }

    @ViewBuilder private var stateLabel: some View {
        switch viewer.state {
        case .noCompiler:
            SettingsLink { Text("No compiler — nothing to preview") }
                .buttonStyle(.plain)
        case .outdated:
            Text("Out of date — press ⌘R")
        case .waiting, .rendering:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("Rendering…")
            }
        case .finished:
            Text(viewer.model.isFlat ? "Rendered (2D shapes)" : "Rendered")
        case .failed(let reason):
            Text(reason)
                .foregroundStyle(theme.error.color)
                .help(reason)
        }
    }

    private var hasFailed: Bool {
        if case .failed = viewer.state { return true }
        return false
    }

    /// Size, triangle count and grid spacing, most useful first.
    private var figures: [String] {
        let mesh = viewer.model.mesh
        let size = [mesh.size.x, mesh.size.y, mesh.size.z].prefix(viewer.model.isFlat ? 2 : 3)
        return [
            size.map(Self.number).joined(separator: " × "),
            "\(mesh.triangleCount.formatted()) triangles",
            "grid \(Self.number(SceneRenderer.gridStep(for: mesh)))",
        ]
    }

    private static func number(_ value: Float) -> String {
        Double(value).formatted(.number.precision(.fractionLength(0...2)))
    }

    private var messages: some View {
        ScrollView {
            Text(viewer.model.messages.joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(width: 420)
        .frame(maxHeight: 200)
    }
}
