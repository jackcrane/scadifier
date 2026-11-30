import SwiftUI

/// The three buttons at the end of the title bar, each drawn as the window it gives.
struct PaneLayoutPicker: View {
    @Bindable var workspace: Workspace

    var body: some View {
        HStack(spacing: 1) {
            ForEach(PaneLayout.allCases) { layout in
                button(layout)
            }
        }
        .padding(2)
        .background(.primary.opacity(0.05), in: Capsule())
    }

    private func button(_ layout: PaneLayout) -> some View {
        let isSelected = workspace.layout == layout
        return Button {
            workspace.layout = layout
        } label: {
            icon(layout)
                .padding(.horizontal, 5)
                .frame(height: 18)
                .background {
                    if isSelected { Capsule().fill(.primary.opacity(0.12)) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(layout.title)
        .accessibilityLabel(layout.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// An outline for the code, a filled square for the model.
    private func icon(_ layout: PaneLayout) -> some View {
        HStack(spacing: 1.5) {
            if layout.showsEditor {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(lineWidth: 1.5)
                    .frame(width: 11, height: 11)
            }
            if layout == .both {
                Rectangle().frame(width: 1, height: 11)
            }
            if layout.showsViewer {
                RoundedRectangle(cornerRadius: 2)
                    .frame(width: 11, height: 11)
            }
        }
        .opacity(0.85)
    }
}
