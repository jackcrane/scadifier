import AppKit
import SwiftUI

/// A name being changed where it stands. Return takes it, Escape leaves the old
/// one, and so does clicking elsewhere if the new one cannot be had. Saying why it
/// cannot is up to whoever holds the field.
struct RenameField: NSViewRepresentable {
    @Binding var text: String
    var font = NSFont.systemFont(ofSize: 12)
    /// Why the name cannot be had, or `nil` if it can.
    let problem: (String) -> String?
    /// `true` to take the new name.
    let finish: (Bool) -> Void

    final class Field: NSTextField {
        /// Being taken out of the window, which ends editing but decides nothing.
        private(set) var isLeaving = false
        private var hasFocused = false

        // Nothing comes after it. AppKit's password AutoFill walks these from whatever
        // field takes the keyboard, and from one in the title bar never stops.
        override var nextValidKeyView: NSView? { nil }
        override var previousValidKeyView: NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            isLeaving = newWindow == nil
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !hasFocused else { return }
            // After a menu that asked for this has closed and given focus back.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                self.hasFocused = true
                window.makeFirstResponder(self)
                // The extension is there to be kept.
                self.currentEditor()?.selectedRange = NSRange(
                    location: 0,
                    length: ((self.stringValue as NSString).deletingPathExtension as NSString).length
                )
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        private var isFinished = false

        init(_ parent: RenameField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                if parent.problem(control.stringValue) != nil {
                    NSSound.beep()
                } else {
                    end(taking: true)
                }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                end(taking: false)
                return true
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? Field, !field.isLeaving else { return }
            end(taking: parent.problem(field.stringValue) == nil)
        }

        private func end(taking: Bool) {
            guard !isFinished else { return }
            isFinished = true
            parent.finish(taking)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field(string: text)
        field.delegate = context.coordinator
        field.font = font
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setAccessibilityLabel(String(localized: "New name"))
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: nsView.intrinsicContentSize.height)
    }
}
