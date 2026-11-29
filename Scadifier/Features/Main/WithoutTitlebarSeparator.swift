import SwiftUI

/// Turns off the line macOS draws under the title bar. It comes and goes with what
/// the views below have scrolled to, so the main window draws its own instead.
struct WithoutTitlebarSeparator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Remover() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Remover: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Once the window's split view has been set up.
            DispatchQueue.main.async { [weak self] in self?.remove() }
        }

        private func remove() {
            guard let window else { return }
            window.titlebarSeparatorStyle = .none
            // A split view's columns each have a say that overrides the window's.
            var waiting = window.contentViewController.map { [$0] } ?? []
            var views = window.contentView.map { [$0] } ?? []
            while let view = views.popLast() {
                if let controller = (view as? NSSplitView)?.delegate as? NSSplitViewController {
                    waiting.append(controller)
                }
                views += view.subviews
            }
            while let controller = waiting.popLast() {
                if let split = controller as? NSSplitViewController {
                    for item in split.splitViewItems {
                        item.titlebarSeparatorStyle = .none
                    }
                }
                waiting += controller.children
            }
        }
    }
}
