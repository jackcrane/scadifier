import SwiftUI

struct EditorStatusBar: View {
    let controller: EditorController

    private var status: EditorStatus { controller.status }
    private var theme: EditorTheme { controller.theme }

    var body: some View {
        HStack(spacing: 12) {
            count(status.errorCount, "xmark.octagon.fill", theme.error, "errors", .error)
            count(status.warningCount, "exclamationmark.triangle.fill", theme.warning, "warnings", .warning)
            compilerLabel
            Spacer(minLength: 8)
            Text("Line \(status.line), Column \(status.column)")
                .monospacedDigit()
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.secondaryText.color)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(theme.gutterBackground.color)
        .overlay(alignment: .top) {
            theme.separator.color.frame(height: 1)
        }
    }

    private func count(
        _ value: Int,
        _ symbol: String,
        _ color: ThemeColor,
        _ noun: String,
        _ severity: DiagnosticSeverity
    ) -> some View {
        Button {
            controller.selectNextDiagnostic(severity)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(value > 0 ? color.color : theme.gutterText.color)
                Text("\(value)").monospacedDigit()
            }
        }
        .buttonStyle(.plain)
        .disabled(value == 0)
        .help("\(value) \(noun). Click to go to the next one.")
        .accessibilityLabel("\(value) \(noun)")
    }

    @ViewBuilder private var compilerLabel: some View {
        switch status.compiler {
        case .unavailable:
            SettingsLink {
                Text("No compiler — syntax checking only")
            }
            .buttonStyle(.plain)
            .help("The bundled OpenSCAD is missing. Run Vendor/OpenSCAD/fetch.sh and rebuild.")
        case .waiting:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel("Checking")
        case .finished:
            if let message = status.unplaced.first?.message {
                Text(message).help(status.unplaced.map(\.message).joined(separator: "\n"))
            }
        case .failed(let reason):
            Text("Compiler failed: \(reason)")
                .foregroundStyle(theme.error.color)
                .help(reason)
        }
    }
}
