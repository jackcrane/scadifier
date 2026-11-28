import SwiftUI

extension ThemeColor {
    var color: Color { Color(nsColor: nsColor) }
}

struct CompletionView: View {
    let model: CompletionModel
    var onAccept: () -> Void

    private var theme: EditorTheme { model.theme }

    var body: some View {
        HStack(spacing: 0) {
            if !model.isHelpOnly {
                list
                    .frame(width: CompletionPanel.listWidth)
                theme.popupBorder.color
                    .frame(width: 1)
            }
            if let symbol = model.selected {
                DocumentationView(symbol: symbol, theme: theme)
                    .id(symbol.id)  // each symbol starts scrolled to the top
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.popupBackground.color)
        .clipShape(.rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.popupBorder.color))
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, symbol in
                        row(symbol, selected: index == model.selection)
                            .id(symbol.id)
                            .onTapGesture(count: 2) {
                                model.selection = index
                                onAccept()
                            }
                            .onTapGesture { model.selection = index }
                    }
                }
                .padding(3)
            }
            .onChange(of: model.selection) {
                if let id = model.selected?.id { proxy.scrollTo(id) }
            }
            .onChange(of: model.items) {
                if let id = model.selected?.id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ symbol: Symbol, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Text(symbol.kind.badge)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 13, height: 13)
                .background(theme.color(for: symbol.kind.tokenKind).color, in: .rect(cornerRadius: 3))
            Text(symbol.name)
                .font(.system(size: theme.fontSize - 1, design: .monospaced))
                .foregroundStyle(selected ? theme.popupSelectionText.color : theme.text.color)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: 18)
        .background(selected ? theme.popupSelection.color : .clear, in: .rect(cornerRadius: 4))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Signature and one sentence up top; scrolling reveals the rest.
struct DocumentationView: View {
    let symbol: Symbol
    let theme: EditorTheme

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    summary
                        // Fill nearly the whole pane so the details start below the fold.
                        .frame(minHeight: geometry.size.height, alignment: .topLeading)
                    details
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(symbol.signature)
                .font(.system(size: theme.fontSize - 1, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.color(for: symbol.kind.tokenKind).color)
            Text(symbol.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.text.color)
            Spacer(minLength: 0)
            Label("Scroll for more", systemImage: "chevron.down")
                .font(.system(size: 9))
                .foregroundStyle(theme.secondaryText.color)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 6)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            theme.popupBorder.color
                .frame(height: 1)
            Text(symbol.details)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryText.color)
                .fixedSize(horizontal: false, vertical: true)
            if let url = symbol.documentationURL {
                Link(destination: url) {
                    Label("OpenSCAD documentation", systemImage: "arrow.up.right.square")
                        .font(.system(size: 11))
                }
                .foregroundStyle(theme.popupLink.color)
                .pointerStyle(.link)
            }
        }
        .padding(.top, 5)
        .padding(.bottom, 8)
    }
}

extension SymbolKind {
    var badge: String {
        switch self {
        case .module: "M"
        case .function: "F"
        case .variable: "V"
        }
    }

    var tokenKind: TokenKind {
        switch self {
        case .module: .builtinModule
        case .function: .builtinFunction
        case .variable: .specialVariable
        }
    }
}
