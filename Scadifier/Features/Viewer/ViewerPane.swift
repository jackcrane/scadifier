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
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 6) {
                    controls
                    viewToggles
                }
                .padding(6)
            }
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
            // Only Done sends: the pencil just puts the pen away.
            toggle("Mark up the model", "pencil.tip", isOn: $viewer.isMarkingUp)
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
                Toggle("Render Automatically", isOn: $viewer.rendersAutomatically)
            }
            .disabled(viewer.isMarkingUp)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }

    private var viewToggles: some View {
        VStack(spacing: 2) {
            toggle("Orthographic", "trapezoid.and.line.horizontal", isOn: $viewer.isOrthographic)
            toggle("Grid and Axes", gridSymbol, isOn: $viewer.showsGrid)
            toggle("Dimensions", "base.unit", isOn: $viewer.showsDimensions)
        }
        .disabled(viewer.isMarkingUp)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }

    /// `graph.3d` arrived with macOS 26.
    private var gridSymbol: String {
        if #available(macOS 26, *) { "graph.3d" } else { "move.3d" }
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

    /// A button that stays lit while what it switches is on.
    private func toggle(_ title: String, _ symbol: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
                .background {
                    if isOn.wrappedValue { RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.15)) }
                }
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }
}

#Preview {
    ViewerPane(viewer: ViewerModel())
}
