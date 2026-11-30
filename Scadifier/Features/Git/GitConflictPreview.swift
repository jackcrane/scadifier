import SwiftUI

/// Yours, incoming and the result, side by side in 3D.
struct GitConflictPreview: View {
    let git: GitModel
    let path: String
    let result: String

    @State private var model = GitConflictPreviewModel()

    private struct Key: Equatable {
        var path: String
        var result: String
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pane(model.panes[0], "Current")
                Divider()
                pane(model.panes[1], "Incoming")
                Divider()
                pane(model.panes[2], "Result")
            }
            HStack {
                Text("Drag any view to turn all three.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Zoom to Fit") { model.frame() }
            }
            .font(.system(size: 11))
            .controlSize(.small)
            .padding(6)
        }
        .task(id: Key(path: path, result: result)) {
            // Not for every letter typed.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.load(path, result: result, from: git.repository)
        }
        .onChange(of: model.isSettled) { model.frameOnce() }
    }

    private func pane(_ pane: GitConflictPreviewModel.Pane, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.vertical, 4)
            ZStack {
                ViewerTheme.scadifier.background.color
                if pane.isMissing {
                    Text("No file")
                        .foregroundStyle(.secondary)
                } else if let view = pane.viewer.view {
                    ModelViewHost(view: view)
                }
            }
            if !pane.isMissing {
                ViewerStatusBar(viewer: pane.viewer)
            }
        }
    }
}
