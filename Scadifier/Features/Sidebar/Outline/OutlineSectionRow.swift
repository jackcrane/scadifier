import SwiftUI

/// A heading in the outline, from a comment in the file.
struct OutlineSectionRow: View {
    let name: String
    /// How far in, as the rows around it are.
    var depth = 0
    let jump: () -> Void

    var body: some View {
        Button(action: jump) {
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.leading, CGFloat(depth) * 12 + 4)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .bottomLeading)
                .padding(.bottom, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
    }
}
