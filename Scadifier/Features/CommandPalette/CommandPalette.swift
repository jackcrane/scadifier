import AppKit
import SwiftUI

/// A window's command palette: a floating panel that takes the keyboard while open.
final class CommandPalette {
    /// Asked each time the palette opens, so the list is current.
    var commands: () -> [PaletteCommand] = { [] }

    private var panel: PalettePanel?

    func toggle(over parent: NSWindow?) {
        if panel != nil {
            close()
        } else if let parent {
            open(over: parent)
        }
    }

    private func open(over parent: NSWindow) {
        let size = NSSize(width: 520, height: 360)
        let panel = PalettePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(
            rootView: CommandPaletteView(commands: commands()) { [weak self] command in
                self?.close()
                // After the panel is gone, and outside the main queue, which a modal
                // panel opened by the command would otherwise hold up.
                RunLoop.main.perform { MainActor.assumeIsolated { command.run() } }
            } cancel: { [weak self] in
                self?.close()
            }
        )
        panel.dismiss = { [weak self] in self?.close() }
        panel.setFrameOrigin(
            NSPoint(x: parent.frame.midX - size.width / 2, y: parent.frame.maxY - size.height - 60)
        )
        self.panel = panel
        parent.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        let parent = panel.parent
        // Not if the user has already moved to another window.
        let wasKey = panel.isKeyWindow
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if wasKey { parent?.makeKey() }
    }
}

private final class PalettePanel: NSPanel {
    var dismiss: () -> Void = {}

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    /// ⇧⌘P again, or ⌘W, puts the palette away.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if (flags == [.command, .shift] && key == "p") || (flags == .command && key == "w") {
            dismiss()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// A search field over the commands that match it.
private struct CommandPaletteView: View {
    let commands: [PaletteCommand]
    let run: (PaletteCommand) -> Void
    let cancel: () -> Void

    @State private var query = ""
    @State private var selection = 0

    private var matches: [PaletteCommand] { commands.matching(query) }

    var body: some View {
        let matches = matches
        VStack(spacing: 0) {
            PaletteSearchField(text: $query) { offset in
                guard !matches.isEmpty else { return }
                selection = (selection + offset + matches.count) % matches.count
            } submit: {
                if matches.indices.contains(selection) { run(matches[selection]) }
            } cancel: {
                cancel()
            }
            .padding(12)
            Divider()
            list(matches)
        }
        .frame(width: 520, height: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .onChange(of: query) { selection = 0 }
    }

    private func list(_ matches: [PaletteCommand]) -> some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, command in
                        row(command, isSelected: index == selection)
                            .onTapGesture { run(command) }
                    }
                }
                .padding(6)
            }
            .overlay {
                if matches.isEmpty {
                    Text("No matching commands")
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: selection) {
                if matches.indices.contains(selection) { scroller.scrollTo(matches[selection].id) }
            }
            .onChange(of: query) {
                if let first = matches.first { scroller.scrollTo(first.id, anchor: .top) }
            }
        }
    }

    private func row(_ command: PaletteCommand, isSelected: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .imageScale(.small)
                .opacity(command.isOn ? 1 : 0)
                .accessibilityHidden(true)
            Text(verbatim: "\(command.category):")
                .foregroundStyle(.secondary)
            Text(verbatim: command.title)
            Spacer(minLength: 8)
            Text(verbatim: command.shortcut)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background {
            if isSelected { RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.12)) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(command.isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// An AppKit field, which takes the keyboard as soon as it appears and hands over
/// the arrows, Return and Escape.
private struct PaletteSearchField: NSViewRepresentable {
    @Binding var text: String
    let move: (Int) -> Void
    let submit: () -> Void
    let cancel: () -> Void

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.initialFirstResponder = self
            window?.makeFirstResponder(self)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PaletteSearchField

        init(_ parent: PaletteSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.move(-1)
            case #selector(NSResponder.moveDown(_:)): parent.move(1)
            case #selector(NSResponder.insertNewline(_:)): parent.submit()
            case #selector(NSResponder.cancelOperation(_:)): parent.cancel()
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.placeholderString = String(localized: "Type a command")
        field.font = .systemFont(ofSize: 16)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.setAccessibilityLabel(String(localized: "Command"))
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }
}
