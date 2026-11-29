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
            .overlay(alignment: .bottom) {
                if viewer.isMarkingUp { markupHint }
            }
            ViewerStatusBar(viewer: viewer)
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            button("Render (⌘R)", "arrow.clockwise") { viewer.render() }
            button("Zoom to Fit (⌘0)", "arrow.up.left.and.down.right.magnifyingglass") {
                viewer.zoomToFit()
            }
            .disabled(viewer.isMarkingUp)
            Button {
                // Only Done sends: the pencil just puts the pen away.
                viewer.isMarkingUp.toggle()
            } label: {
                Image(systemName: "pencil.tip")
                    .frame(width: 20, height: 18)
                    .foregroundStyle(viewer.isMarkingUp ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .background {
                        if viewer.isMarkingUp { RoundedRectangle(cornerRadius: 4).fill(Color.accentColor) }
                    }
            }
            .buttonStyle(.borderless)
            .help("Mark up the model")
            .accessibilityLabel("Mark up the model")
            .accessibilityAddTraits(viewer.isMarkingUp ? .isSelected : [])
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
            .disabled(viewer.isMarkingUp)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(6)
    }

    private var markupHint: some View {
        HStack(spacing: 8) {
            // The pen is also for the user's own use: instructions only when asked.
            if viewer.isMarkupRequested() {
                Text("Draw on the model, then send it to the assistant.")
            }
            Button("Clear") { viewer.clearMarkup() }
                .disabled(!viewer.hasMarkup)
            Button("Done") { viewer.finishMarkup() }
        }
        .font(.callout)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: ChatStyle.radius))
        .padding(8)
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
