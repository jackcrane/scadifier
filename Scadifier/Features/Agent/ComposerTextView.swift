import AppKit
import SwiftUI

/// The prompt's text field. `TextEditor` would take file drags for itself and type
/// their paths; this one leaves them to the panel, which attaches them.
struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    /// Return was pressed; Shift-Return starts a new line instead.
    let submit: () -> Void

    private static let heights: ClosedRange<CGFloat> = 36...100

    final class TextView: NSTextView {
        override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView

        init(_ parent: ComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)),
                NSApp.currentEvent?.modifierFlags.contains(.shift) != true
            else { return false }
            parent.submit()
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // Matching sizes to start from, which the text then keeps to as both resize.
        let frame = NSRect(x: 0, y: 0, width: 200, height: Self.heights.lowerBound)
        let view = TextView(frame: frame)
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.textColor = .textColor
        view.drawsBackground = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(String(localized: "Message"))
        view.unregisterDraggedTypes()

        let scroll = NSScrollView(frame: frame)
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text { view.string = text }
        view.isEditable = context.environment.isEnabled
    }

    /// As tall as what is written, within limits.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        // The text container keeps 5 points clear at each side.
        let used = ((text.isEmpty || text.hasSuffix("\n") ? text + " " : text) as NSString).boundingRect(
            with: CGSize(width: max(width - 10, 1), height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font]
        ).height
        return CGSize(width: width, height: min(max(used, Self.heights.lowerBound), Self.heights.upperBound))
    }
}
