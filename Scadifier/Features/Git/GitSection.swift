import SwiftUI

/// A heading in the Git panel, with what can be added under it, and its entries.
struct GitSection<Content: View>: View {
    let title: LocalizedStringKey
    var count: Int?
    var add: (label: LocalizedStringKey, action: () -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                if let count {
                    Text("\(count)")
                        .font(.system(size: 11))
                }
                Spacer(minLength: 0)
                if let add {
                    Button(action: add.action) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help(add.label)
                    .accessibilityLabel(Text(add.label))
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
            content
        }
    }
}
