import SwiftUI

/// Below the outline of a file that is in no project: makes one for it.
struct ConvertToProjectBar: View {
    let workspace: Workspace

    @State private var isExplaining = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                workspace.convertToProject()
            } label: {
                Label("Convert to Project", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
                .onHover { isExplaining = $0 }
                // Shown at once, where a system tooltip would keep the reader waiting.
                .popover(isPresented: $isExplaining, arrowEdge: .top) {
                    Text(Self.explanation)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 220, alignment: .leading)
                        .padding(10)
                }
                .accessibilityLabel(Text(Self.explanation))
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private static let explanation: LocalizedStringResource =
        "Converting your file to a project will create a folder in which you can store and reference related files"
}
