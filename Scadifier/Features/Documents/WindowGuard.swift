import AppKit
import SwiftUI

/// Ties a `Workspace` to its window: asks about unsaved changes before it closes,
/// and marks the close button while there are some.
struct WindowGuard: NSViewRepresentable {
    let workspace: Workspace
    let isEdited: Bool

    /// Stands in front of SwiftUI's own window delegate, passing on all it is asked.
    final class Delegate: NSObject, NSWindowDelegate {
        nonisolated(unsafe) weak var original: (any NSWindowDelegate)?
        weak var workspace: Workspace?

        nonisolated override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }

        nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
            original
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard original?.windowShouldClose?(sender) ?? true else { return false }
            return workspace?.confirmClosingAll() ?? true
        }

        func windowWillClose(_ notification: Notification) {
            workspace?.windowClosed()
            original?.windowWillClose?(notification)
        }

        func windowDidBecomeKey(_ notification: Notification) {
            workspace?.becameFrontmost()
            original?.windowDidBecomeKey?(notification)
        }
    }

    final class View: NSView {
        let guardian = Delegate()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.delegate !== guardian, let workspace = guardian.workspace else { return }
            guardian.original = window.delegate
            window.delegate = guardian
            workspace.attach(window)
        }
    }

    func makeNSView(context: Context) -> View {
        let view = View()
        view.guardian.workspace = workspace
        return view
    }

    func updateNSView(_ view: View, context: Context) {
        view.window?.isDocumentEdited = isEdited
    }
}
