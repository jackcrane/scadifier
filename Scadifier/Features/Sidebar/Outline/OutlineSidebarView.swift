import SwiftUI

/// The sidebar's Outline panel: the file's structure. Clicking an entry moves the
/// editor's caret there, and the entry holding the caret stays highlighted.
struct OutlineSidebarView: View {
    @Bindable var outline: OutlineModel
    /// Shown below the entries, above the filter.
    var footer: ConvertToProjectBar?

    var body: some View {
        VStack(spacing: 0) {
            if let items = outline.items {
                if items.isEmpty {
                    empty
                    footer.padding(.bottom, 8)
                } else {
                    list
                    footer
                    OutlineFilterField(text: $outline.filter)
                }
            } else {
                Color.clear
                footer.padding(.bottom, 8)
            }
        }
    }

    private var empty: some View {
        OutlineEmptyState(
            symbol: "list.bullet.indent",
            title: "No Outline Yet",
            message: "Modules, functions, variables and shapes appear here as you write them.",
            actionTitle: outline.isDocumentBlank ? "Insert Example" : nil,
            action: outline.onInsertExample
        )
    }

    @ViewBuilder private var list: some View {
        let rows = outline.rows
        if rows.isEmpty {
            OutlineEmptyState(
                symbol: "magnifyingglass",
                title: "No Matches",
                message: "Nothing in this file is named “\(outline.filter)”.",
                actionTitle: "Clear Filter",
                action: { outline.filter = "" }
            )
        } else {
            let current = outline.currentID
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            entry(row, isCurrent: row.id == current)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }
                // Follow the caret, but only as far as needed to keep it in sight.
                .onChange(of: current) {
                    if let current { proxy.scrollTo(current) }
                }
            }
        }
    }

    @ViewBuilder private func entry(_ row: OutlineModel.Row, isCurrent: Bool) -> some View {
        if row.item.kind == .section {
            OutlineSectionRow(name: row.item.name) { outline.jump(to: row.item) }
                .id(row.id)
        } else {
            OutlineRow(row: row, isCurrent: isCurrent) {
                outline.jump(to: row.item)
            } toggle: {
                if NSEvent.modifierFlags.contains(.option) {
                    outline.toggleAll(under: row.item)
                } else {
                    outline.toggle(row.item)
                }
            }
            .id(row.id)
        }
    }
}

#Preview {
    OutlineSidebarView(outline: EditorController(text: SampleDocument.text).outline)
        .frame(width: 220, height: 500)
}
