import AppKit
import SwiftUI

private struct DiagnosticList: View {
    let diagnostics: [Diagnostic]
    let theme: EditorTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(diagnostics.enumerated()), id: \.offset) { _, diagnostic in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(
                        systemName: diagnostic.severity == .error
                            ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle((diagnostic.severity == .error ? theme.error : theme.warning).color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(diagnostic.message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.text.color)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(diagnostic.origin == .syntax ? "Syntax" : "Compiler")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText.color)
                    }
                }
            }
        }
        .padding(8)
        .frame(width: 290, alignment: .leading)
        .background(theme.popupBackground.color)
    }
}

/// Shows the messages for a hovered squiggle or clicked gutter marker.
final class DiagnosticPopover {
    /// A new one each time: new content in one still closing can overflow the stack.
    private var popover: NSPopover?
    private(set) var shown: [Diagnostic] = []

    var isShown: Bool { popover?.isShown == true }

    func show(_ diagnostics: [Diagnostic], theme: EditorTheme, relativeTo rect: NSRect, of view: NSView) {
        guard !diagnostics.isEmpty else { return close() }
        if isShown, shown == diagnostics { return }
        close()
        shown = diagnostics
        let popover = NSPopover()
        popover.contentViewController = Self.content(DiagnosticList(diagnostics: diagnostics, theme: theme))
        popover.behavior = .semitransient
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        self.popover = popover
    }

    func close() {
        shown = []
        popover?.close()
        popover = nil
    }

    /// Sized once, inside a plain view. A hosting view that is the popover's own
    /// resizes its window at each layout, which lays it out again, without end.
    private static func content(_ list: DiagnosticList) -> NSViewController {
        let hosting = NSHostingView(rootView: list)
        let size = hosting.fittingSize
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        let controller = NSViewController()
        controller.view = NSView(frame: hosting.frame)
        controller.view.addSubview(hosting)
        controller.preferredContentSize = size
        return controller
    }
}
