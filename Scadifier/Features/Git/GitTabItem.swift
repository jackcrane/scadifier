import SwiftUI

/// The git tab: marked with its symbol, as it is not one of the files.
struct GitTabItem: View {
    let workspace: Workspace

    @State private var isHovered = false

    private var isSelected: Bool { workspace.gitView != nil }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                workspace.showGitTab()
            } label: {
                Label("Git", systemImage: "arrow.triangle.branch")
                    .labelStyle(.titleAndIcon)
                    .fixedSize()
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .padding(.leading, 8)
                    .padding(.trailing, 2)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            Button {
                workspace.closeGitTab()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isSelected || isHovered ? 1 : 0)
            .padding(.trailing, 3)
            .accessibilityLabel("Close Git")
        }
        .frame(height: DocumentTabBar.tabHeight)
        .background {
            shape.fill(
                isSelected
                    ? AnyShapeStyle(Color(nsColor: EditorTheme.scadifier.background.nsColor))
                    : AnyShapeStyle(.primary.opacity(isHovered ? 0.11 : 0.06))
            )
        }
        .overlay {
            if isSelected {
                shape.stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    .mask(alignment: .top) { Rectangle().padding(.bottom, 1) }
            }
        }
        .padding(.bottom, isSelected ? 0 : 1)
        .onHover { isHovered = $0 }
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
    }
}
