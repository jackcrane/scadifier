import SwiftUI

/// One file's tab: its name, whether it has unsaved changes, and a close button.
struct DocumentTabItem: View {
    let tab: DocumentTab
    let isSelected: Bool
    let select: () -> Void
    /// A double click: save, or rename what is saved.
    let rename: () -> Void
    let close: () -> Void

    @State private var isHovered = false

    private let theme = EditorTheme.scadifier

    var body: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                Text(tab.name)
                    .lineLimit(1)
                    // Never cut short; the row scrolls instead.
                    .fixedSize()
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .padding(.leading, 8)
                    .padding(.trailing, 2)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Alongside, so that a single click selects without waiting for a second.
            .simultaneousGesture(TapGesture(count: 2).onEnded(rename))
            .accessibilityAction(named: tab.url == nil ? Text("Save") : Text("Rename"), rename)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(tab.isEdited ? Text("Edited") : Text(verbatim: ""))
            // A dot for unsaved changes, which gives way to the close button.
            Button(action: close) {
                Image(systemName: showsDot ? "circle.fill" : "xmark")
                    .font(.system(size: showsDot ? 6 : 8, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            // Its room is kept while hidden, so that tabs never change width.
            .opacity(isSelected || isHovered || tab.isEdited ? 1 : 0)
            .padding(.trailing, 3)
            .accessibilityLabel("Close \(tab.name)")
        }
        .frame(height: DocumentTabBar.tabHeight)
        .background {
            shape.fill(
                isSelected
                    ? AnyShapeStyle(Color(nsColor: theme.background.nsColor))
                    : AnyShapeStyle(.primary.opacity(isHovered ? 0.11 : 0.06))
            )
        }
        // Outlined above and at the sides, and open below.
        .overlay {
            if isSelected {
                shape.stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    .mask(alignment: .top) { Rectangle().padding(.bottom, 1) }
            }
        }
        // The others stop short of the rule below.
        .padding(.bottom, isSelected ? 0 : 1)
        .onHover { isHovered = $0 }
        .help(tab.url?.path ?? tab.name)
    }

    private var showsDot: Bool { tab.isEdited && !isHovered }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
    }
}
