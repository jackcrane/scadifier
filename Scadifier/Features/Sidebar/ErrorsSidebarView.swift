import SwiftUI

/// The sidebar's Errors panel: what is wrong with the file. Clicking an entry
/// moves the editor there, and the assistant can be asked to fix them.
struct ErrorsSidebarView: View {
    let status: EditorStatus
    /// While the assistant is working it cannot be asked for more.
    let isFixDisabled: Bool
    let select: (Problem) -> Void
    let fix: ([Problem]) -> Void

    private let theme = EditorTheme.scadifier

    var body: some View {
        if status.problems.isEmpty {
            empty
        } else {
            list
        }
    }

    @ViewBuilder private var empty: some View {
        switch status.compiler {
        case .failed(let reason):
            OutlineEmptyState(symbol: "exclamationmark.triangle", title: "Compiler Failed", message: reason)
        case .unavailable:
            OutlineEmptyState(
                symbol: "checkmark",
                title: "No Syntax Errors",
                message: "There is no compiler, so only the syntax is checked."
            )
        case .waiting, .checking, .finished:
            OutlineEmptyState(
                symbol: "checkmark",
                title: "No Problems",
                message: "Errors and warnings appear here as you write."
            )
        }
    }

    /// The button follows the last entry, until there are too many to show at
    /// once: then they scroll and it stays at the bottom.
    private var list: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                entries
                fixButton
            }
            ScrollView {
                entries
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                fixButton.frostedBar(.bottom)
            }
        }
    }

    private var entries: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .failed(let reason) = status.compiler {
                Text("Compiler failed: \(reason)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.error.color)
                    .padding(6)
            }
            ForEach(Array(status.problems.enumerated()), id: \.offset) { _, problem in
                ProblemRow(problem: problem, isFixDisabled: isFixDisabled) {
                    select(problem)
                } fix: {
                    fix([problem])
                }
                .contextMenu {
                    Button("Fix with AI") { fix([problem]) }
                        .disabled(isFixDisabled)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(problem.summary, forType: .string)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    private var fixButton: some View {
        Button {
            fix(status.problems)
        } label: {
            Label("Fix with AI", systemImage: "sparkles")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(isFixDisabled)
        .help(isFixDisabled ? "The assistant is busy" : "Ask the assistant to fix these problems")
        .padding(8)
    }
}

#Preview {
    let status = EditorStatus()
    status.problems = [
        Problem(severity: .error, message: "Syntax error", origin: .syntax, line: 3),
        Problem(severity: .warning, message: "Ignoring unknown module 'cubee'", origin: .compiler, line: 8),
    ]
    return ErrorsSidebarView(status: status, isFixDisabled: false, select: { _ in }, fix: { _ in })
        .frame(width: 220, height: 400)
}
