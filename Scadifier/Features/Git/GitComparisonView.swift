import SwiftUI

/// Two 3D views, before and after, that turn together.
struct GitComparisonView: View {
    let git: GitModel
    let request: GitComparisonModel.Request
    /// What the two sides are called.
    let titles: (before: String, after: String)

    @State private var model = GitComparisonModel()

    private struct Key: Equatable {
        var request: GitComparisonModel.Request
        var generation: Int
    }

    /// A commit's files never change; those on disk may with any reading.
    private var key: Key {
        Key(request: request, generation: request.after == nil ? git.generation : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            if let failure = model.failure {
                OutlineEmptyState(symbol: "exclamationmark.triangle", title: "Git Failed", message: failure)
            } else if model.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.entry == nil {
                OutlineEmptyState(
                    symbol: "cube",
                    title: "Nothing to Show",
                    message: "There is no .scad file to build. Switch to Code to see what changed."
                )
            } else {
                HStack(spacing: 0) {
                    pane(titles.before, model.before, missing: "This file didn't exist yet.")
                    Divider()
                    pane(titles.after, model.after, missing: "This file was deleted.")
                }
            }
        }
        .task(id: key) { await model.load(request, from: git.repository) }
        .onChange(of: model.isSettled) { model.frameOnce() }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker(
                "Model:",
                selection: Binding {
                    model.entry
                } set: {
                    model.show($0)
                }
            ) {
                ForEach(model.files, id: \.self) { file in
                    Text(file).tag(String?.some(file))
                }
            }
            .fixedSize()
            .help("The file built on both sides")
            Spacer(minLength: 0)
            Button("Zoom to Fit") { model.frame() }
            Menu("View") {
                ForEach(OrbitCamera.Preset.allCases) { preset in
                    Button(preset.rawValue) { model.look(preset) }
                }
                Divider()
                Toggle("Orthographic", isOn: $model.isOrthographic)
                Toggle("Grid and Axes", isOn: $model.showsGrid)
                Toggle("Dimensions", isOn: $model.showsDimensions)
            }
            .fixedSize()
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    private func pane(
        _ title: String,
        _ side: GitComparisonModel.Side,
        missing: LocalizedStringKey
    ) -> some View {
        VStack(spacing: 0) {
            ZStack {
                ViewerTheme.scadifier.background.color
                if side.file == nil {
                    Text(missing)
                        .foregroundStyle(.secondary)
                } else if let view = side.viewer.view {
                    ModelViewHost(view: view)
                    if side.viewer.state == .finished, side.viewer.model.mesh.isEmpty {
                        Text("Nothing to show")
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                    }
                } else {
                    Text("This Mac cannot draw 3D previews.")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .padding(6)
            }
            if side.file != nil {
                ViewerStatusBar(viewer: side.viewer)
            }
        }
    }
}
