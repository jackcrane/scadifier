import SwiftUI

/// Right pane of the main window: the 3D preview of the program.
struct ViewerPane: View {
    @Bindable var viewer: ViewerModel
    private let theme = ViewerTheme.scadifier

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                theme.background.color
                if let view = viewer.view {
                    ModelViewHost(view: view)
                    if viewer.state == .finished, viewer.model.mesh.isEmpty {
                        Text("Nothing to show")
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                    }
                } else {
                    Text("This Mac cannot draw 3D previews.")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .topTrailing) { controls }
            ViewerStatusBar(viewer: viewer)
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            button("Render (⌘R)", "arrow.clockwise") { viewer.render() }
            button("Zoom to Fit (⌘0)", "arrow.up.left.and.down.right.magnifyingglass") {
                viewer.zoomToFit()
            }
            menu("Render style", "square.3.layers.3d") {
                Picker("Render Style", selection: $viewer.style) {
                    ForEach(RenderStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            menu("View options", "cube") {
                ForEach(OrbitCamera.Preset.allCases) { preset in
                    Button(preset.rawValue) { viewer.look(preset) }
                        .keyboardShortcut(preset.shortcut)
                }
                Divider()
                Toggle("Orthographic", isOn: $viewer.isOrthographic)
                Toggle("Grid and Axes", isOn: $viewer.showsGrid)
                Toggle("Dimensions", isOn: $viewer.showsDimensions)
                Divider()
                Toggle("Render Automatically", isOn: $viewer.rendersAutomatically)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(6)
    }

    private func menu(
        _ title: String,
        _ symbol: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        Menu(content: content) {
            Image(systemName: symbol)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 18)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }
}

#Preview {
    ViewerPane(viewer: ViewerModel())
}
