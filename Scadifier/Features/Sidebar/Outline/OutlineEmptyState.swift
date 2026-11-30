import SwiftUI

/// Shown when there is nothing to list.
struct OutlineEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    /// An example, set apart under the message.
    var code: AttributedString?
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tint)
                .frame(width: 56, height: 56)
                .background(.tint.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if let code {
                Text(code)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(EditorTheme.scadifier.background.color, in: RoundedRectangle(cornerRadius: 7))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.12))
                    }
                    .padding(.top, 4)
            }
            if let actionTitle {
                Button(actionTitle, action: action)
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    OutlineEmptyState(
        symbol: "list.bullet.indent",
        title: "No Outline Yet",
        message: "Modules, functions, variables and shapes appear here as you write them.",
        actionTitle: "Insert Example"
    )
    .frame(width: 220, height: 400)
}
