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
    private let popover = NSPopover()
    private(set) var shown: [Diagnostic] = []

    var isShown: Bool { popover.isShown }

    func show(_ diagnostics: [Diagnostic], theme: EditorTheme, relativeTo rect: NSRect, of view: NSView) {
        guard !diagnostics.isEmpty else { return close() }
        if popover.isShown, shown == diagnostics { return }
        close()
        shown = diagnostics
        let controller = NSHostingController(rootView: DiagnosticList(diagnostics: diagnostics, theme: theme))
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        popover.behavior = .semitransient
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    func close() {
        shown = []
        popover.close()
    }
}
