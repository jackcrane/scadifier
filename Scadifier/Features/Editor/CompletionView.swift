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
                DocumentationView(
                    symbol: symbol,
                    theme: theme,
                    showsPreview: model.showsPreview
                )
                .frame(maxHeight: .infinity, alignment: .top)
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

extension SymbolKind {
    var badge: String {
        switch self {
        case .module: "M"
        case .function: "F"
        case .variable: "V"
        case .operation: "O"
        }
    }

    var tokenKind: TokenKind {
        switch self {
        case .module: .builtinModule
        case .function: .builtinFunction
        case .variable: .specialVariable
        case .operation: .operatorSymbol
        }
    }
}
