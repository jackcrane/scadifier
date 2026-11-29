import AppKit
import SwiftUI

/// Ties a `Workspace` to its window: puts its tabs in the title bar, asks about
/// unsaved changes before it closes, and marks the close button while there are some.
struct WindowGuard: NSViewRepresentable {
    let workspace: Workspace
    let isEdited: Bool
    /// From the window's right edge to where the tabs begin.
    let tabsWidth: CGFloat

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
        /// A title bar accessory, not a toolbar item: it takes exactly the width it
        /// is given, where a toolbar moves an item that is wide into its overflow menu.
        private let tabs = NSTitlebarAccessoryViewController()

        var tabsWidth: CGFloat = 0 {
            didSet {
                guard tabsWidth != oldValue else { return }
                tabs.view.setFrameSize(NSSize(width: tabsWidth, height: tabs.view.frame.height))
            }
        }

        func showTabs(of workspace: Workspace) {
            let content = NSHostingView(rootView: DocumentTabBar(workspace: workspace))
            // The width is set here, not asked of the content.
            content.sizingOptions = []
            content.frame = NSRect(x: 0, y: 0, width: tabsWidth, height: DocumentTabBar.tabHeight)
            tabs.view = content
            tabs.layoutAttribute = .right
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.delegate !== guardian, let workspace = guardian.workspace else { return }
            guardian.original = window.delegate
            window.delegate = guardian
            window.addTitlebarAccessoryViewController(tabs)
            workspace.attach(window)
        }
    }

    func makeNSView(context: Context) -> View {
        let view = View()
        view.guardian.workspace = workspace
        view.tabsWidth = tabsWidth
        view.showTabs(of: workspace)
        return view
    }

    func updateNSView(_ view: View, context: Context) {
        view.window?.isDocumentEdited = isEdited
        view.tabsWidth = tabsWidth
    }
}
