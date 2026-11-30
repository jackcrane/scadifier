import SwiftUI

/// What changed, as models where a solid differs and as code where none does:
/// before and after in 3D, with what differs between them, all turning together.
struct GitComparisonView: View {
    let workspace: Workspace
    let git: GitModel
    let request: GitComparisonModel.Request
    /// What the two sides are called.
    let titles: (before: String, after: String)
    /// The same differences as code.
    let patch: GitPatch
    let open: (String) -> Void

    @State private var model = GitComparisonModel()

    private struct Key: Equatable {
        var request: GitComparisonModel.Request
        var generation: Int
    }

    /// A commit's files never change; those on disk may with any reading.
    private var key: Key {
        Key(request: request, generation: request.after == nil ? git.generation : 0)
    }

    /// Known to have no model worth looking at.
    private var isOnlyCode: Bool { model.isSorted && !model.hasGeometryChange }

    var body: some View {
        content
            .task(id: key) { await model.load(request, from: git.repository) }
            .onChange(of: model.isSettled) { model.frameOnce() }
            // There is then no choice of Visual to offer.
            .onChange(of: isOnlyCode, initial: true) { workspace.gitHasOnlyCode = isOnlyCode }
    }

    @ViewBuilder private var content: some View {
        if !workspace.gitComparesVisually || isOnlyCode {
            GitPatchView(patch: patch, open: open)
        } else if let failure = model.failure {
            OutlineEmptyState(symbol: "exclamationmark.triangle", title: "Git Failed", message: failure)
        } else if !model.isSorted {
            ProgressView("Comparing geometry…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                controls
                Divider()
                if let entry = model.entry, model.changesGeometry(of: entry) {
                    models
                } else {
                    code(of: model.entry)
                }
            }
        }
    }

    private var models: some View {
        HStack(spacing: 0) {
            pane(titles.before, model.before, missing: "This file didn't exist yet.")
            Divider()
            differencePane
            Divider()
            pane(titles.after, model.after, missing: "This file was deleted.")
        }
    }

    /// For a part picked that builds the same solid as before.
    @ViewBuilder private func code(of path: String?) -> some View {
        let files = patch.files.filter { $0.path == path }
        if files.isEmpty {
            OutlineEmptyState(
                symbol: "equal",
                title: "No Change",
                message: "This file and what it builds are as they were."
            )
        } else {
            GitPatchView(patch: GitPatch(files: files), open: open)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker(
                "Model:",
                selection: Binding {
                    model.entry
                } set: {
                    model.pick($0)
                }
            ) {
                ForEach(model.groups, id: \.change) { group in
                    if let change = group.change {
                        Section(change.title) { options(group.files) }
                    } else {
                        options(group.files)
                    }
                }
            }
            .fixedSize()
            .help("The file built on both sides")
            Spacer(minLength: 0)
            if let entry = model.entry, model.changesGeometry(of: entry) {
                viewControls
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    private var viewControls: some View {
        HStack(spacing: 10) {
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
    }

    private func options(_ files: [String]) -> some View {
        ForEach(files, id: \.self) { file in
            Text(file).tag(String?.some(file))
        }
    }

    private var differencePane: some View {
        VStack(spacing: 0) {
            ZStack {
                ViewerTheme.scadifier.background.color
                if let view = model.differenceView {
                    ModelViewHost(view: view)
                }
                switch model.difference {
                case .building:
                    ProgressView()
                        .controlSize(.small)
                case .failed(let reason):
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                case .ready:
                    EmptyView()
                }
            }
            .overlay(alignment: .topLeading) { badge(String(localized: "Difference")) }
            legend
        }
    }

    private var legend: some View {
        HStack(spacing: 10) {
            if model.difference == .ready(isSame: true) {
                Text("No difference in geometry")
            } else {
                key(Color(red: 180 / 255, green: 186 / 255, blue: 196 / 255), "Unchanged")
                key(Color(red: 229 / 255, green: 72 / 255, blue: 77 / 255), "Changed")
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(EditorTheme.scadifier.gutterBackground.color)
        .overlay(alignment: .top) {
            EditorTheme.scadifier.separator.color.frame(height: 1)
        }
    }

    private func key(_ color: Color, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
        }
    }

    private func badge(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.regularMaterial, in: Capsule())
            .padding(6)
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
            .overlay(alignment: .topLeading) { badge(title) }
            if side.file != nil {
                ViewerStatusBar(viewer: side.viewer)
            }
        }
    }
}
