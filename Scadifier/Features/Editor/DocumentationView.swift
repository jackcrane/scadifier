import SwiftUI

/// Signature and one sentence, a rule, then the longer explanation. All of it shows
/// at once; the popup is made tall enough.
struct DocumentationView: View {
    let symbol: Symbol
    let theme: EditorTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(symbol.signature)
                .font(.system(size: theme.fontSize - 1, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.color(for: symbol.kind.tokenKind).color)
            Text(symbol.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.text.color)
            theme.popupBorder.color
                .frame(height: 1)
                .padding(.vertical, 2)
            Text(symbol.details)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryText.color)
            if let url = symbol.documentationURL {
                Link(destination: url) {
                    Label("OpenSCAD documentation", systemImage: "arrow.up.right.square")
                        .font(.system(size: 11))
                }
                .foregroundStyle(theme.popupLink.color)
                .pointerStyle(.link)
                .padding(.top, 2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(width: CompletionPanel.documentationWidth, alignment: .leading)
    }
}
