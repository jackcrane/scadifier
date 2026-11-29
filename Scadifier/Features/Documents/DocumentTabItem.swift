import SwiftUI

/// One file's tab: its name, whether it has unsaved changes, and a close button.
struct DocumentTabItem: View {
    let tab: DocumentTab
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .leading) {
            Button(action: select) {
                Text(tab.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .padding(.horizontal, 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(tab.isEdited ? Text("Edited") : Text(verbatim: ""))
            // A dot for unsaved changes, which gives way to the close button.
            Button(action: close) {
                Image(systemName: isHovered || !tab.isEdited ? "xmark" : "circle.fill")
                    .font(.system(size: isHovered || !tab.isEdited ? 9 : 7, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isHovered || tab.isEdited ? 1 : 0)
            .padding(.leading, 4)
            .accessibilityLabel("Close \(tab.name)")
        }
        .frame(minWidth: 60, maxWidth: 180)
        .frame(height: 26)
        .background(
            .primary.opacity(isSelected ? 0.12 : isHovered ? 0.06 : 0),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .onHover { isHovered = $0 }
        .help(tab.url?.path ?? tab.name)
    }
}
