import AppKit
import SwiftUI

/// Laid over part of a title bar, keeps a drag that starts there from moving the
/// window.
///
/// AppKit settles that before any gesture is heard, from what the views there say
/// of themselves. This says no, and otherwise stays out of the way.
struct WindowHold: NSViewRepresentable {
    final class View: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        /// Clicks go to what is beneath.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) {}
}
