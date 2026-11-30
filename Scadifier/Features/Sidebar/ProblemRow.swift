import SwiftUI

/// An entry of the Errors panel. Clicking it goes to the line, if it has one here;
/// its sparkles ask the assistant to fix it alone.
struct ProblemRow: View {
    let problem: Problem
    let isFixDisabled: Bool
    let select: () -> Void
    let fix: () -> Void

    @State private var isHovered = false
    private let theme = EditorTheme.scadifier

    private var isError: Bool { problem.severity == .error }

    var body: some View {
        HStack(spacing: 0) {
            entry
            Button(action: fix) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(isFixDisabled)
            .help(isFixDisabled ? "The assistant is busy" : "Fix this with AI")
            .accessibilityLabel("Fix with AI")
        }
        .background(
            .primary.opacity(isHovered ? 0.06 : 0),
            in: RoundedRectangle(cornerRadius: 5)
        )
        .onHover { isHovered = $0 }
    }

    private var entry: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle((isError ? theme.error : theme.warning).color)
                    .accessibilityLabel(isError ? "Error" : "Warning")
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.message)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(place)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(problem.message)
    }

    private var place: String {
        var parts = [
            problem.origin == .syntax ? String(localized: "Syntax") : String(localized: "Compiler")
        ]
        if let file = problem.file { parts.append(file) }
        if let line = problem.line { parts.append(String(localized: "Line \(line)")) }
        return parts.joined(separator: " · ")
    }
}
