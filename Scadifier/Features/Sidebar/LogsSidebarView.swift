import SwiftUI

/// The sidebar's Logs panel: what the file's `echo()` calls print. Clicking an
/// entry highlights its line in the editor.
struct LogsSidebarView: View {
    let status: EditorStatus
    /// Takes a one-based line.
    var select: (Int) -> Void = { _ in }

    /// The entry being pointed out.
    @State private var flashed: Int?

    var body: some View {
        if status.logs.isEmpty {
            // With nothing to show, a request is answered by the panel alone.
            empty.onChange(of: status.logReveal, initial: true) {
                status.answeredReveal = status.logReveal?.id
            }
        } else {
            list
        }
    }

    @ViewBuilder private var empty: some View {
        if status.compiler == .unavailable {
            OutlineEmptyState(
                symbol: "text.alignleft",
                title: "No Logs",
                message: "There is no compiler, so echo() output cannot be shown."
            )
        } else {
            OutlineEmptyState(
                symbol: "text.alignleft",
                title: "No Logs",
                message: "Call echo() to produce logs:",
                code: Self.example
            )
        }
    }

    /// `echo("width", width);`, colored as the editor would.
    private static var example: AttributedString {
        let theme = EditorTheme.scadifier
        let parts: [(String, TokenKind?)] = [
            ("echo", .builtinModule), ("(", nil), ("\"width\"", .string), (", ", nil),
            ("width", .variable), (");", nil),
        ]
        return parts.reduce(into: AttributedString()) { result, part in
            var piece = AttributedString(part.0)
            piece.foregroundColor = part.1.map { theme.color(for: $0).color } ?? theme.text.color
            result += piece
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(status.logs.enumerated()), id: \.offset) { index, entry in
                        LogRow(entry: entry, isFlashed: flashed == index) {
                            if let line = entry.line { select(line) }
                        }
                        .contextMenu {
                            Button("Copy") { copy(entry.plainText) }
                            Button("Copy All") {
                                copy(status.logs.map(\.plainText).joined(separator: "\n"))
                            }
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .task(id: status.logReveal?.id) {
                await reveal(with: proxy)
            }
        }
    }

    /// Scrolls to the first entry of the `echo` asked for, and flashes it.
    private func reveal(with proxy: ScrollViewProxy) async {
        guard status.isRevealPending, let request = status.logReveal else { return }
        // A panel only now shown has to lay out before it can scroll.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        status.answeredReveal = request.id
        guard let index = status.logs.firstIndex(where: { $0.number == request.number }) else { return }
        proxy.scrollTo(index, anchor: .center)
        flashed = index
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(.easeOut(duration: 0.6)) { flashed = nil }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

#Preview {
    let status = EditorStatus()
    let calls = [EchoInstrumentation.Call(line: 3, arguments: ["\"width\"", "width", "size"])]
    status.logs = [LogEntry("__scad_echo = 0, \"width\", 10, [1, 2, 3]", calls: calls)]
    return LogsSidebarView(status: status)
        .frame(width: 220, height: 400)
}
