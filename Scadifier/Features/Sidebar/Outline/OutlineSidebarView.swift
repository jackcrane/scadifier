import SwiftUI

/// The sidebar's Outline panel: the file's structure. Clicking an entry moves the
/// editor's caret there, and the entry holding the caret stays highlighted.
struct OutlineSidebarView: View {
    @Bindable var outline: OutlineModel

    var body: some View {
        if let items = outline.items {
            if items.isEmpty {
                empty
            } else {
                VStack(spacing: 0) {
                    list
                    filterField
                }
            }
        } else {
            Color.clear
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
            Button {
                outline.jump(to: row.item)
            } label: {
                Text(row.item.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .bottomLeading)
                    .padding(.bottom, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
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

    private var filterField: some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Filter", text: $outline.filter)
                .textFieldStyle(.plain)
                .onExitCommand { outline.filter = "" }
            if !outline.filter.isEmpty {
                Button {
                    outline.filter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(.primary.opacity(0.07), in: Capsule())
        .padding(8)
    }
}

#Preview {
    OutlineSidebarView(outline: EditorController(text: SampleDocument.text).outline)
        .frame(width: 220, height: 500)
}
