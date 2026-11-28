import SwiftUI

/// Signature and one sentence, a rule, then the longer explanation, with a picture
/// to the right for symbols that have one. All of it shows at once; the popup is made
/// tall enough.
struct DocumentationView: View {
    let symbol: Symbol
    let theme: EditorTheme
    var showsPreview = true

    @Environment(\.colorScheme) private var colorScheme

    private static let textWidth = CompletionPanel.documentationWidth
    private static let previewMargin: CGFloat = 6

    private var example: String? {
        showsPreview ? PreviewExamples.source(for: symbol) : nil
    }

    /// How wide the popup's documentation is for `symbol`.
    static func width(for symbol: Symbol, showsPreview: Bool) -> CGFloat {
        guard showsPreview, PreviewExamples.source(for: symbol) != nil else { return textWidth }
        return textWidth + 1 + SymbolPreviews.size.width + 2 * previewMargin
    }

    var body: some View {
        HStack(spacing: 0) {
            text
                .frame(width: Self.textWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .top)
            if let example {
                theme.popupBorder.color
                    .frame(width: 1)
                preview(of: example)
                    .padding(Self.previewMargin)
            }
        }
        // As tall as the taller of the two sides.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var text: some View {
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
    }

    /// A still picture. Its space is reserved from the start, so nothing jumps.
    private func preview(of source: String) -> some View {
        let isDark = colorScheme == .dark
        return ZStack {
            if let image = SymbolPreviews.shared.image(for: source, isDark: isDark) {
                Image(decorative: image, scale: 2)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: SymbolPreviews.size.width, height: SymbolPreviews.size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: "\(isDark)\(source)") {
            await SymbolPreviews.shared.load(source, isDark: isDark)
        }
    }
}
