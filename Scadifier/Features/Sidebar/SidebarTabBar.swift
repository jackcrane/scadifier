import SwiftUI

/// A segmented track of icons, like Xcode's navigator. The selected tab is filled
/// with the accent color, shows its name, and takes all the width left over.
struct SidebarTabBar: View {
    @Binding var selection: SidebarTab

    private let height: CGFloat = 28
    private let inset: CGFloat = 2

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SidebarTab.allCases) { tab in
                button(for: tab)
                    .overlay(alignment: .leading) {
                        if hasSeparator(before: tab) {
                            Color(nsColor: .separatorColor)
                                .frame(width: 1, height: height / 2)
                        }
                    }
            }
        }
        .padding(inset)
        .background(.primary.opacity(0.07), in: Capsule())
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    /// Only between two unselected tabs; the filled one needs no rule beside it.
    private func hasSeparator(before tab: SidebarTab) -> Bool {
        let tabs = SidebarTab.allCases
        guard let index = tabs.firstIndex(of: tab), index > 0 else { return false }
        return tab != selection && tabs[index - 1] != selection
    }

    private func button(for tab: SidebarTab) -> some View {
        let isSelected = tab == selection
        return Button {
            selection = tab
        } label: {
            HStack(spacing: 0) {
                Image(systemName: tab.symbol)
                if isSelected {
                    // Icon at one end of the tab, name at the other.
                    Spacer(minLength: 4)
                    Text(tab.title)
                        .lineLimit(1)
                }
            }
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, isSelected ? 10 : 0)
            .frame(minWidth: 34, maxWidth: isSelected ? .infinity : 34)
            .frame(height: height - 2 * inset)
            .background {
                if isSelected {
                    Capsule().fill(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var selection = SidebarTab.outline
    SidebarTabBar(selection: $selection)
        .frame(width: 220)
}
