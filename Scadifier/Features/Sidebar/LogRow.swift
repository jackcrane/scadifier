import SwiftUI

/// An entry of the Logs panel: each value of one `echo()` after its name, with
/// the line it was called on at the right. Clicking it highlights that line.
struct LogRow: View {
    let entry: LogEntry
    var isFlashed = false
    let select: () -> Void

    @State private var isHovered = false
    private let theme = EditorTheme.scadifier

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 4) {
                if entry.values.isEmpty {
                    row(nil, showsLine: true)
                }
                ForEach(Array(entry.values.enumerated()), id: \.offset) { index, value in
                    row(value, showsLine: index == 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.primary.opacity(isHovered ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 7))
            .background(
                Color.accentColor.opacity(isFlashed ? 0.45 : 0),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(entry.line.map { String(localized: "Highlight line \($0)") } ?? "")
    }

    /// All on one line if it fits; otherwise the value goes under, and wraps.
    private func row(_ value: LogEntry.Value?, showsLine: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                label(value).fixedSize()
                text(value).lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                if showsLine { lineNumber }
            }
            VStack(alignment: .leading, spacing: 2) {
                if value?.label != nil || showsLine {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        label(value)
                        Spacer(minLength: 8)
                        if showsLine { lineNumber }
                    }
                }
                text(value).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func label(_ value: LogEntry.Value?) -> some View {
        if let label = value?.label {
            Text(verbatim: label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    /// A string is a message, read as prose; the rest are values of the code.
    private func text(_ value: LogEntry.Value?) -> some View {
        Group {
            if let value {
                Text(verbatim: value.text)
                    .font(.system(size: 12, design: value.kind == .string ? .default : .monospaced))
                    .foregroundStyle(color(of: value.kind))
            } else {
                Text("Nothing")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder private var lineNumber: some View {
        if let line = entry.line {
            Text("Line \(line)")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func color(of kind: LogEntry.Value.Kind) -> Color {
        switch kind {
        case .string, .other: .primary
        case .number: theme.color(for: .number).color
        case .keyword: theme.color(for: .keyword).color
        }
    }
}
