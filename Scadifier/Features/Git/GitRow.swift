import SwiftUI

/// An entry of the Git panel, lit under the pointer.
struct GitRow<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            content
        }
        .font(.system(size: 12))
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(.primary.opacity(isHovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 5))
        .onHover { isHovered = $0 }
    }
}
