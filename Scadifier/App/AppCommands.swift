import SwiftUI

/// Menu bar commands for the app. Add new menus and menu items here.
struct AppCommands: Commands {
    @FocusedValue(\.viewer) private var viewer
    @FocusedValue(\.viewport) private var viewport
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()
        CommandMenu("Editor") {
            // These go to whatever has focus, so they act only in the code editor.
            // The text view also takes these with Shift held, as ⌘{ and ⌘}.
            Button("Shift Right") { send(#selector(CodeTextView.shiftLinesRight)) }
                .keyboardShortcut("]")
            Button("Shift Left") { send(#selector(CodeTextView.shiftLinesLeft)) }
                .keyboardShortcut("[")
            Button("Move Line Up") { send(#selector(CodeTextView.moveSelectedLinesUp)) }
                .keyboardShortcut(.upArrow, modifiers: .option)
            Button("Move Line Down") { send(#selector(CodeTextView.moveSelectedLinesDown)) }
                .keyboardShortcut(.downArrow, modifiers: .option)
            Divider()
            Button("Toggle Comment") { send(#selector(CodeTextView.toggleLineComment)) }
                .keyboardShortcut("/")
        }
        CommandMenu("Viewport") {
            Button("Render") { viewer?.render() }
                .keyboardShortcut("r")
                .disabled(viewer == nil)
            Button("Zoom to Fit") { viewport?.fit() }
                .keyboardShortcut("0")
                .disabled(viewport == nil)
            Divider()
            // ⌥⌘1 to ⌥⌘7.
            Menu("Render Style") {
                ForEach(Array(RenderStyle.allCases.enumerated()), id: \.element) { index, style in
                    Toggle(
                        style.title,
                        isOn: Binding(
                            get: { viewer?.style == style },
                            set: { _ in viewer?.style = style }
                        )
                    )
                    .keyboardShortcut(
                        KeyEquivalent(Character("\(index + 1)")),
                        modifiers: [.command, .option]
                    )
                }
            }
            .disabled(viewer == nil)
            Divider()
            // ⌘1 to ⌘7, in the order the viewer's own menu lists them.
            ForEach(Array(OrbitCamera.Preset.allCases.enumerated()), id: \.element) { index, preset in
                Button("\(preset.rawValue) View") { viewport?.look(preset) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    .disabled(viewport == nil)
            }
        }
        CommandMenu("Evaluate") {
            Button("Wall Thickness") {
                guard let source = viewer?.source() else { return }
                openWindow(id: WallThicknessWindow.id, value: WallThicknessRequest(source: source))
            }
            .disabled(viewer == nil)
        }
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }
}

extension FocusedValues {
    /// The viewer of the frontmost window.
    @Entry var viewer: ViewerModel?
    /// The 3D view of the frontmost window, whatever it shows.
    @Entry var viewport: ModelView?
}
