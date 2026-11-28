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
            Menu {
                Picker("Render Style", selection: $viewer.style) {
                    ForEach(RenderStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                ForEach(OrbitCamera.Preset.allCases) { preset in
                    Button(preset.rawValue) { viewer.look(preset) }
                }
                Divider()
                Toggle("Orthographic", isOn: $viewer.isOrthographic)
                Toggle("Grid and Axes", isOn: $viewer.showsGrid)
                Divider()
                Toggle("Render Automatically", isOn: $viewer.rendersAutomatically)
            } label: {
                Image(systemName: "cube")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("View options")
            .accessibilityLabel("View options")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(6)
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
