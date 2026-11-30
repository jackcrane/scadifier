import SwiftUI

/// Menu bar commands for the app. Add new menus and menu items here.
struct AppCommands: Commands {
    @FocusedValue(\.viewer) private var viewer
    @FocusedValue(\.viewport) private var viewport
    @FocusedValue(\.sidebarTab) private var sidebarTab
    @FocusedValue(\.commandPalette) private var commandPalette
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()
        CommandGroup(after: .sidebar) {
            Button("Command Palette…") { commandPalette?.toggle(over: Workspace.key?.window) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(commandPalette == nil)
            Button("AI Assistant") {
                guard let sidebarTab else { return }
                sidebarTab.wrappedValue = sidebarTab.wrappedValue == .ai ? .outline : .ai
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(sidebarTab == nil)
        }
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
            Divider()
            // The text view also takes these as typed without Shift, as ⌘=.
            Button("Increase Text Size") { TextSize.change(by: 1) }
                .keyboardShortcut("+")
            Button("Decrease Text Size") { TextSize.change(by: -1) }
                .keyboardShortcut("-")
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
            ForEach(OrbitCamera.Preset.allCases) { preset in
                Button("\(preset.rawValue) View") { viewport?.look(preset) }
                    .keyboardShortcut(preset.shortcut)
                    .disabled(viewport == nil)
            }
        }
        CommandMenu("Evaluate") {
            Button("Wall Thickness") {
                guard let source = viewer?.source() else { return }
                openWindow(
                    id: WallThicknessWindow.id,
                    value: WallThicknessRequest(source: source, directory: viewer?.directory)
                )
            }
            .disabled(viewer == nil)
        }
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }
}

extension OrbitCamera.Preset {
    /// ⌘1 to ⌘7, in the order the menus list them.
    var shortcut: KeyboardShortcut {
        let number = (Self.allCases.firstIndex(of: self) ?? 0) + 1
        return KeyboardShortcut(KeyEquivalent(Character("\(number)")))
    }
}

extension FocusedValues {
    /// The viewer of the frontmost window.
    @Entry var viewer: ViewerModel?
    /// The 3D view of the frontmost window, whatever it shows.
    @Entry var viewport: ModelView?
    /// The sidebar tab of the frontmost window.
    @Entry var sidebarTab: Binding<SidebarTab>?
    /// The command palette of the frontmost window.
    @Entry var commandPalette: CommandPalette?
}
